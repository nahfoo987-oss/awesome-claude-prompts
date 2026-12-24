import Foundation
import Testing
@testable import HiveCore

@Suite struct OrbTests {
    @Test func particlesAreRepeatableBoundedAndEvenlyMixed() {
        let a = Orb.particles(), b = Orb.particles()
        #expect(a.count == b.count && a.count < 72_000)
        #expect(a[1234].closed == b[1234].closed)
        #expect(MemoryLayout<Orb.Particle>.stride == 48)
        for p in a { for v in [p.closed, p.open] { #expect(abs(v.x) < 1.6 && abs(v.y) < 1.6 && abs(v.z) < 1.6) } }
        // Drawing only the first 60% has to thin every part about equally.
        for part in Orb.Part.allCases where part != .disc {
            let all = a.filter { $0.look.x == Float(part.rawValue) }.count, some = a.prefix(a.count * 6 / 10).filter { $0.look.x == Float(part.rawValue) }.count
            #expect(all > 0 && abs(Double(some) / Double(all) - 0.6) < 0.08, "\(part)")
        }
    }
    @Test func cameraRotationKeepsLengthsAndStaysInLimits() {
        var c = Orb.Camera(); c.yaw = 1.1; c.pitch = -0.6
        let r = c.rows
        for v in [r.0, r.1, r.2] { #expect(abs((v * v).sum() - 1) < 1e-5) }
        #expect(abs(Orb.dot(r.0, r.1)) < 1e-5 && abs(Orb.dot(r.1, r.2)) < 1e-5)
        for _ in 0..<50 { c.drag(0, 500, radius: 200); c.magnify(1.5) }
        #expect(c.pitch == 1.35 && c.zoom == Orb.Camera.zooms.upperBound)
    }
    @Test func cameraArrivesAtTheSamePlaceAtAnyFrameRate() {
        var goal = Orb.Camera(); goal.yaw = 2; goal.open = 1
        var fast = Orb.Camera(), slow = Orb.Camera()
        for _ in 0..<60 { fast.follow(goal, seconds: 1 / 60) }
        for _ in 0..<15 { slow.follow(goal, seconds: 1 / 15) }
        #expect(abs(fast.yaw - slow.yaw) < 0.001 && abs(fast.open - slow.open) < 0.001)
        for _ in 0..<600 { fast.follow(goal, seconds: 1 / 60) }
        #expect(fast == goal)
    }
    @Test func nodesStayPutWhenOthersAppearAndCanBeHit() {
        let agents = AgentFamily.allCases.map { Orb.Node(.agent($0), lit: true) }
        let more = agents + [Orb.Node(.project("/a"), lit: false)]
        for i in agents.indices {
            #expect(Orb.place(agents[i], index: i, of: agents, phase: 9, open: 0) == Orb.place(more[i], index: i, of: more, phase: 9, open: 0))
        }
        let camera = Orb.Camera()
        let seen = more.enumerated().map { camera.project(Orb.place($1, index: $0, of: more, phase: 9, open: 0)) }
        for (i, p) in seen.enumerated() where p.z > 0 { #expect(Orb.hit(p.x + 0.005, p.y, in: seen, reach: 0.05) == i) }
        #expect(Orb.hit(5, 5, in: seen, reach: 0.05) == nil)
        #expect(Orb.hit(0, 0, in: [.init(0, 0, -0.9), .init(0.01, 0, 0.9)], reach: 0.05) == 1)
    }
    /// Writes the particles for a preview outside the app: HIVE_ORB_DUMP=file.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HIVE_ORB_DUMP"] != nil)) func dump() throws {
        let p = Orb.particles()
        try p.withUnsafeBytes { Data($0) }.write(to: URL(fileURLWithPath: ProcessInfo.processInfo.environment["HIVE_ORB_DUMP"]!))
    }
}
