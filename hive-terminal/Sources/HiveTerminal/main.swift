import AppKit

// `--metrics [seconds]` and `--doctor` print facts and exit without opening a window.
if Diagnostics.run(CommandLine.arguments) { exit(0) }

let application = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
