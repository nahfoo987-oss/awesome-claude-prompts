import Foundation
import HiveCore

/// Command-line checks that use the app's own code, so its readings can be compared with macOS tools.
enum Diagnostics {
    static func run(_ arguments: [String]) -> Bool {
        if let i = arguments.firstIndex(of: "--metrics") {
            metrics(seconds: arguments.indices.contains(i + 1) ? Double(arguments[i + 1]) ?? 10 : 10)
            return true
        }
        if arguments.contains("--doctor") {
            let done = DispatchSemaphore(value: 0)
            Task.detached { await doctor(); done.signal() }
            done.wait()
            return true
        }
        return false
    }

    private static func metrics(seconds: Double) {
        let s = HardwareMonitor { _ in }.reading(over: min(max(seconds, 1), 120))
        var out: [String: Any] = ["seconds": seconds, "memoryTotal": s.memoryTotal, "thermal": s.thermal, "cores": s.cores]
        out["cpu"] = s.cpu; out["memoryUsed"] = s.memoryUsed; out["swapUsed"] = s.swapUsed
        out["gpu"] = s.gpu; out["pressure"] = s.pressure?.rawValue; out["footprint"] = s.appFootprint
        guard let data = try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]) else { return }
        print(String(decoding: data, as: UTF8.self))
    }

    /// Where each agent was looked for and found. Installs nothing.
    private static func doctor() async {
        let environment = ProcessInfo.processInfo.environment, home = NSHomeDirectory()
        let shell = LaunchBuilder.loginShell(environment: environment)
        let path = await ToolDiscovery.loginPath(shell: shell, environment: environment)
        let folders = path + ToolDiscovery.fallbackDirectories(home: home)
        print("Login shell: \(shell), \(path.count) folders in PATH")
        let tools = await ToolDiscovery.discover(ToolDiscovery.agents, in: folders)
        for family in AgentFamily.allCases {
            for name in family.programs {
                if let t = tools.first(where: { $0.name == name }) {
                    print("\(family.title): \(name) \(t.version ?? "(version unknown)") at \(Format.home(t.path))")
                } else { print("\(family.title): \(name) not found") }
            }
        }
        let existing = folders.filter { FileManager.default.fileExists(atPath: $0) }
        var seen = Set<String>()
        print("Folders searched: " + existing.filter { seen.insert($0).inserted }.map(Format.home).joined(separator: ", "))
        for (name, place) in [("Antigravity app", "/Applications/Antigravity.app"), ("Ollama app", "/Applications/Ollama.app")] {
            print("\(name): \(FileManager.default.fileExists(atPath: place) ? "installed" : "not found")")
        }
        if let models = await OllamaClient().models() { print("Ollama server: running, \(models.filter(\.isLocal).count) local models") }
        else { print("Ollama server: not running") }
    }
}
