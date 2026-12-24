import Foundation
import Testing
@testable import HiveCore

/// A finished helper must be seen as finished while other programs start and keep running.
/// Git commands used to look hung for as long as a neighbour that had inherited one of their descriptors.
@Suite struct SpawnRaceTests {
    @Test func neighboursDontDelayAFinishedHelper() async {
        let slow = await withTaskGroup(of: Double.self) { group in
            for lane in 0..<8 {
                group.addTask {
                    var worst = 0.0
                    for _ in 0..<60 {
                        if lane < 4 {
                            let t = Date()
                            _ = await Subprocess.run("/bin/ls", ["/"], timeout: 6)
                            worst = max(worst, Date().timeIntervalSince(t))
                        } else {
                            _ = await LineProcess.run("/bin/sleep", ["0.02"], directory: "/", environment: [:], timeout: 5) { _ in }
                        }
                    }
                    return worst
                }
            }
            for _ in 0..<40 {
                group.addTask {
                    try? await Task.sleep(for: .milliseconds(Int.random(in: 0..<400)))
                    _ = await LineProcess.run("/bin/sleep", ["5"], directory: "/", environment: [:], timeout: 8) { _ in }
                    return 0
                }
            }
            return await group.reduce(0, max)
        }
        #expect(slow < 3, "a helper that exits at once took \(slow) s to be noticed")
    }
}
