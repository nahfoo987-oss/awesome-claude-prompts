import Foundation
import Testing
@testable import HiveCore

@Suite struct DialMotionTests {
    let a = DialMotion.Reading(time: 10, cpu: 0.2, memory: 0.5), b = DialMotion.Reading(time: 12, cpu: 0.6, memory: 0.5)

    @Test func slicesCoverTheInterval() {
        let s = DialMotion.slices(from: a, to: b)
        #expect(s.count == 4 && s.first?.start == 10 && s.last?.end == 12)
        #expect(zip(s, s.dropFirst()).allSatisfy { $0.end == $1.start })
        #expect(s == DialMotion.slices(from: a, to: b))
        #expect(s.allSatisfy { x in !x.particles.isEmpty && x.particles.allSatisfy { $0.time >= x.start && $0.time <= x.end && $0.radius < 1 } })
    }
    @Test func pausesAndMissingValuesDrawNothing() {
        #expect(DialMotion.slices(from: a, to: .init(time: 40, cpu: 0.1, memory: 0.1)).isEmpty)
        #expect(DialMotion.slices(from: b, to: a).isEmpty)
        #expect(DialMotion.slices(from: a, to: .init(time: 12, cpu: nil, memory: nil)).allSatisfy { $0.particles.isEmpty })
    }
    /// New readings enter just before twelve o'clock and leave just after it.
    @Test func ringTurnsOnceAMinute() {
        let s = DialMotion.slices(from: a, to: b)[0], start = DialMotion.angle(s.start)
        #expect(abs(start - DialMotion.turn(s.appears) - 2 * .pi * 0.992) < 1e-9)
        #expect(abs(start - DialMotion.turn(s.disappears) - 2 * .pi * 0.008) < 1e-9)
        #expect(abs(DialMotion.turn(70) - DialMotion.turn(10) - 2 * .pi) < 1e-9)
    }
    @Test func motionAdapts() {
        func level(visible: Bool = true, active: Bool = true, reduce: Bool = false, low: Bool = false, thermal: String = "nominal", pressure: HardwareSample.Pressure? = .normal) -> MotionLevel {
            .choose(visible: visible, active: active, reduceMotion: reduce, lowPower: low, thermal: thermal, pressure: pressure)
        }
        #expect(level() == .full && level(active: false) == .reduced && level(low: true) == .reduced)
        #expect(level(thermal: "serious") == .minimal && level(pressure: .warning) == .minimal)
        #expect(level(visible: false) == .stepped && level(reduce: true) == .stepped && level(pressure: .critical) == .stepped && level(thermal: "critical") == .stepped)
    }
    @Test func frameStatsFindHitches() throws {
        var times = (0..<60).map { Double($0) / 60 }
        let smooth = try #require(FrameStats(times: times, duration: 1))
        #expect(smooth.hitches == 0 && abs(smooth.framesPerSecond - 60) < 0.01 && abs(smooth.medianMs - 16.67) < 0.01)
        times.removeSubrange(30..<33)
        let rough = try #require(FrameStats(times: times, duration: 1))
        #expect(rough.hitches == 1 && abs(rough.longestMs - 66.67) < 0.01)
        #expect(FrameStats(times: [1], duration: 1) == nil)
        // Ten regular frames, then nothing for a second: no gap shows it, the silence does.
        let stopped = try #require(FrameStats(times: (0..<10).map { 5 + Double($0) / 60 }, duration: 1.15, from: 5))
        let silence = try #require(stopped.silentEndMs)
        #expect(stopped.hitches == 0 && abs(silence - 1000) < 1)
    }
}

@Suite struct PrivacyTests {
    @Test(arguments: [
        "export OPENAI_API_KEY=sk-proj-abcDEF1234567890abcDEF1234567890", "Authorization: Bearer abcdef1234567890ABCDEF", "ghp_abcdefghijklmnopqrstuvwxyz0123456789",
        "AWS AKIAIOSFODNN7EXAMPLE", "postgres://me:hunter2hunter@db.local/x", "\"password\": \"correct horse battery\"", "DB_PASSWORD='abcd efgh'",
        "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3.SflKxwRJSMeKKF2QT4", "-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaC1rZXk\nQyNTUx\n-----END OPENSSH PRIVATE KEY-----",
        "-----BEGIN PRIVATE KEY-----\ncut off here",
    ]) func hidesSecrets(_ text: String) {
        let m = SecretMask.apply(text)
        #expect(m.contains(SecretMask.mark), "\(text)")
        for s in ["1234567890", "hunter2", "battery", "efgh", "AKIAIOS", "b3Blb", "cut off", "SflK", "abcdefghijklmnop"] { #expect(!m.contains(s), "\(m)") }
        #expect(SecretMask.apply(m) == m)
    }
    @Test(arguments: ["git commit -m 'token bucket limiter'", "tokens: 1200", "commit 3f786850e387550fdab836ed7e6dc881de23001b", "https://example.com:8080/a@b", "ls -la /usr/local", "Basic usage of the tool"])
    func leavesOrdinaryText(_ text: String) { #expect(SecretMask.apply(text) == text) }

    @Test func savedScrollbackIsMasked() throws {
        let d = temporaryDirectory(), store = TranscriptStore(directory: d), id = UUID()
        let text = "hello\nAPI_KEY=abcdefgh12345678"
        try store.save(text, for: id, masking: false)
        #expect(store.load(id) == text)
        store.maskExisting()
        #expect(store.load(id) == "hello\nAPI_KEY=" + SecretMask.mark)
        store.eraseAll()
        #expect(store.load(id) == nil)
    }
    @Test func privatePanesNeverReachDisk() throws {
        let open = PaneState(launcher: .shell, directory: "/a"), hidden = PaneState(launcher: .shell, directory: "/secret", isPrivate: true)
        var mixed = TabState(pane: open); mixed.split(axis: .horizontal, adding: hidden)
        var s = WorkspaceState(); s.tabs = [TabState(pane: PaneState(launcher: .shell, directory: "/secret2", isPrivate: true)), mixed]; s.selectedTab = s.tabs[0].id
        let w = s.withoutPrivatePanes()
        #expect(w.tabs.count == 1 && w.tabs[0].panes == [open] && w.tabs[0].isConsistent && w.selectedTab == mixed.id)
        #expect(!String(decoding: try JSONEncoder().encode(w), as: UTF8.self).contains("secret"))
    }
    @Test func retentionAndErase() {
        let d = temporaryDirectory(), h = SessionHistory(directory: d)
        h.begin(SessionRecord(launcher: .shell, directory: "/old", project: nil, started: Date(timeIntervalSinceNow: -9 * 86_400), ended: Date(timeIntervalSinceNow: -8 * 86_400), outcome: .exited(code: 0)))
        h.begin(SessionRecord(launcher: .shell, directory: "/new", project: nil))
        h.prune(olderThan: 7 * 86_400)
        #expect(h.records.map(\.directory) == ["/new"] && SessionHistory(directory: d).records.map(\.directory) == ["/new"])
        h.eraseAll()
        #expect(SessionHistory(directory: d).records.isEmpty)
    }
    @Test func settingsAreOptionalInOldFiles() throws {
        var o = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(WorkspaceState())) as? [String: Any])
        o["privacy"] = nil
        #expect(try JSONDecoder().decode(WorkspaceState.self, from: JSONSerialization.data(withJSONObject: o)).privacy == nil)
    }
}
