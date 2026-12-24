import AppKit
import HiveCore
import Metal
import ScreenCaptureKit

/// The project the scripts make for tests that drive the app. They mark it, so none of your own projects can be used by mistake,
/// and they have to give the app a data folder of its own too.
enum SampleProject {
    static var path: String? {
        let env = ProcessInfo.processInfo.environment
        guard env["HIVE_HOME"]?.isEmpty == false, let p = env["HIVE_VERIFY_PROJECT"], FileManager.default.fileExists(atPath: p + "/.git/hive-sample") else { return nil }
        return p
    }
}

/// `-frameTest <file.json>` measures how smooth Genesis is, then quits. Started by scripts/genesis-perf.sh.
/// Two things are recorded: when the window's picture changed on screen, as ScreenCaptureKit reports it, and
/// how regularly the main thread ran. The first counts Core Animation's frames too, which the app can't see itself.
@MainActor
final class FrameTest: NSObject {
    struct Case: Codable { let name: String; let seconds: Double; let shown: FrameStats?; let presented: FrameStats?; let mainThread: FrameStats?; let appCPUPercent: Double; let gpuPercent: Double?; let memoryMB: Double?; let switchMs: [String: [Double]]? }
    struct Report: Codable {
        let renderer: String, motion: String, displayHz: Int, window: String, thermal: String, lowPower: Bool
        let capture: String, cases: [Case]
    }
    private let model: AppModel, window: NSWindow, path: String
    private var link: CADisplayLink?
    private var ticks: [TimeInterval] = []
    private let counter = FrameCounter()
    private var stream: SCStream?
    private var cases: [Case] = []
    private var switches: [String: [Double]] = [:]

    init(model: AppModel, window: NSWindow, path: String) { self.model = model; self.window = window; self.path = path }

    func start() {
        Task {
            // Shell opens in the project. It has to be the script's own, never one of yours.
            guard let sample = SampleProject.path else {
                FileHandle.standardError.write(Data("The frame test needs a sample project. Start it with scripts/genesis-perf.sh.\n".utf8)); exit(2)
            }
            model.state.projectPath = sample
            model.show(.genesis)
            // The ring needs its 60 seconds of readings before the load is representative.
            let settle = UserDefaults.standard.string(forKey: "frameSettle") ?? "66"
            await pause(Double(settle) ?? 66)
            let capture = await beginCapture()
            PresentedFrames.on = true
            let l = window.contentView!.displayLink(target: self, selector: #selector(tick))
            l.add(to: .main, forMode: .common); link = l
            await pause(1)
            await run("still") { await self.pause(12) }
            await run("typing") {
                for i in 0..<80 { await self.key(i % 8 == 7 ? " " : "a"); await self.pause(0.08) }
            }
            await run("resizing") {
                let f = self.window.frame
                for i in 0..<240 {
                    let k = sin(Double(i) / 240 * 4 * .pi) * 60
                    self.window.setFrame(NSRect(x: f.minX, y: f.minY, width: f.width - 60 + k, height: f.height - 40 + k * 0.6), display: true)
                    await self.pause(1.0 / 60)
                }
                self.window.setFrame(f, display: true)
            }
            model.show(.shell); await pause(2); model.show(.genesis); await pause(1)
            await run("switching") {
                for i in 0..<12 { await self.timed(i % 2 == 0 ? .shell : .genesis); await self.pause(0.7) }
            }
            await swarm()
            link?.invalidate()
            try? await stream?.stopCapture()
            let screen = window.screen ?? NSScreen.main
            let report = Report(renderer: DialRenderer.current.rawValue, motion: UserDefaults.standard.string(forKey: "dialMotion") ?? "adaptive",
                                displayHz: screen?.maximumFramesPerSecond ?? 0, window: "\(Int(window.frame.width))x\(Int(window.frame.height)) @\(screen?.backingScaleFactor ?? 0)x",
                                thermal: model.hardware.latest.thermal, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled, capture: capture, cases: cases)
            let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
            do { try e.encode(report).write(to: URL(fileURLWithPath: path)) } catch { print("could not write \(path): \(error)") }
            // Started from the run loop, not from this task: quitting waits for work on the main actor, which this task would still occupy.
            RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        }
        // Off the main actor, so it still works when the main thread is the thing that's stuck.
        DispatchQueue.global().asyncAfter(deadline: .now() + 210) { FileHandle.standardError.write(Data("FRAME TEST TIMEOUT\n".utf8)); _exit(3) }
    }

    /// Swarm with two agents at work, which is when its picture moves. The run is invented: only the drawing is measured.
    private func swarm() async {
        model.show(.swarm); await pause(1.5)
        var review = ReviewRun(project: "/tmp/frame-test", objective: "Frame test, no agent is running", check: "true", implementer: .claude, reviewer: .codex, verifier: .local("frame-test"))
        review.phase = .review; review.owner = getpid()
        let verifying = ["role": AgentRole.verifier.rawValue]
        var events = [CollabEvent(.task, from: .hive, to: .claude, "Task"), CollabEvent(.change, from: .claude, "Change"), CollabEvent(.reviewRequest, from: .claude, to: .codex, "Review"),
                      CollabEvent(.review, from: .codex, to: .claude, "Changes", facts: ["verdict": "changes"]), CollabEvent(.agentStarted, from: .claude, ""), CollabEvent(.agentStarted, from: .codex, ""),
                      CollabEvent(.agentStarted, from: .local("frame-test"), "", facts: verifying)]
        model.collab.present(review, events); await pause(1)
        await run("swarm") { await self.pause(12) }
        await run("swarm-msgs") {
            for i in 0..<16 {
                events.append(i % 2 == 0 ? CollabEvent(.report, from: .claude, to: .codex, "Report \(i)") : CollabEvent(.review, from: .codex, to: .claude, "Review \(i)", facts: ["verdict": "changes"]))
                self.model.collab.present(review, events); await self.pause(0.4)
            }
        }
        await run("to swarm") {
            for i in 0..<8 { await self.timed(i % 2 == 0 ? .genesis : .swarm); await self.pause(0.7) }
        }
    }

    private func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    @objc private func tick() { ticks.append(CACurrentMediaTime()) }

    private func key(_ s: String) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                        context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: 0) { NSApp.postEvent(e, atStart: false) }
        }
    }

    /// From asking for a workspace until its views are built, laid out, drawn and handed to the window server.
    private func timed(_ w: WorkspaceKind) async {
        let t = CACurrentMediaTime()
        model.show(w)
        await withCheckedContinuation { c in
            DispatchQueue.main.async { self.window.contentView?.layoutSubtreeIfNeeded(); self.window.displayIfNeeded(); CATransaction.flush(); c.resume() }
        }
        switches[w.rawValue, default: []].append((CACurrentMediaTime() - t) * 1000)
    }

    private func run(_ name: String, _ work: () async -> Void) async {
        await pause(0.5)
        ticks = []; switches = [:]; _ = counter.take(); _ = PresentedFrames.take()
        let t = CACurrentMediaTime(), cpu = Self.cpu()
        let began = Date()
        await work()
        let seconds = CACurrentMediaTime() - t, used = Self.cpu() - cpu
        let presented = PresentedFrames.take()
        // GPU is the whole Mac's, from the same readings the app shows.
        let readings = model.hardware.history.filter { $0.date >= began }
        func mean(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }
        cases.append(Case(name: name, seconds: seconds, shown: FrameStats(times: counter.take(), duration: seconds, from: t), presented: name == "resizing" ? nil : FrameStats(times: presented, duration: seconds, from: t),
                          mainThread: FrameStats(times: ticks, duration: seconds, from: t), appCPUPercent: used / seconds * 100,
                          gpuPercent: mean(readings.compactMap(\.gpu)).map { $0 * 100 }, memoryMB: mean(readings.compactMap { $0.appFootprint.map { Double($0) / 1_048_576 } }), switchMs: switches.isEmpty ? nil : switches))
    }

    private static func cpu() -> Double {
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        func s(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
        return s(u.ru_utime) + s(u.ru_stime)
    }

    /// Asks for this app's own window only, at reduced size, and keeps no pictures.
    private func beginCapture() async -> String {
        do {
            let content = try await SCShareableContent.currentProcess
            guard let w = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { return "the window wasn't listed" }
            let c = SCStreamConfiguration()
            c.width = 710; c.height = 430; c.minimumFrameInterval = CMTime(value: 1, timescale: 120); c.queueDepth = 8; c.showsCursor = false
            let s = SCStream(filter: SCContentFilter(desktopIndependentWindow: w), configuration: c, delegate: nil)
            try s.addStreamOutput(counter, type: .screen, sampleHandlerQueue: counter.queue)
            try await s.startCapture()
            stream = s
            return "ok"
        } catch { return "not available: \(error.localizedDescription)" }
    }
}

/// When the orb's or Swarm's own Metal picture reached the display, as Metal reports it. A second witness beside the screen
/// recording: if only the recording has a gap, the recorder had it. Not used while the window changes size: Metal then reports most
/// pictures as dropped although they show, as a test with a different grey in every picture proved. Does nothing outside a frame test.
enum PresentedFrames {
    nonisolated(unsafe) static var on = false
    private static let lock = NSLock()
    nonisolated(unsafe) private static var times: [TimeInterval] = []
    static func watch(_ d: CAMetalDrawable) {
        guard on else { return }
        d.addPresentedHandler { shown in
            guard shown.presentedTime > 0 else { return }  // 0 means it was dropped
            lock.lock(); times.append(shown.presentedTime); lock.unlock()
        }
    }
    static func take() -> [TimeInterval] { lock.lock(); defer { times = []; lock.unlock() }; return times }
}

final class FrameCounter: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "hive.frames", qos: .userInteractive)
    private var times: [TimeInterval] = []
    private static let tick: Double = { var i = mach_timebase_info_data_t(); mach_timebase_info(&i); return Double(i.numer) / Double(i.denom) / 1e9 }()

    func take() -> [TimeInterval] { queue.sync { defer { times = [] }; return times } }

    func stream(_ stream: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let info = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let status = info[.status] as? Int, status == SCFrameStatus.complete.rawValue, let at = info[.displayTime] as? UInt64 else { return }
        times.append(Double(at) * Self.tick)
    }
}
