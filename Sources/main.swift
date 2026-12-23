// FastSwipe: speeds up the macOS animation for moving between Spaces and into
// Mission Control. No network code, no logs; it stores only its own settings.
import AppKit

let args = CommandLine.arguments
func value(after flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

let app = NSApplication.shared
if args.contains("--self-test") { exit(selfTest() ? 0 : 1) }
if let path = value(after: "--render") { render(to: path); exit(0) }

let delegate = App(Settings(store: .standard))
if let path = value(after: "--live-test") {
    delegate.onReady = { DispatchQueue.global().asyncAfter(deadline: .now() + 1) { liveTest(delegate, path: path) } }
}
if let path = value(after: "--calibrate") {
    delegate.onReady = { DispatchQueue.global().asyncAfter(deadline: .now() + 1) { calibrate(delegate, path: path) } }
}
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
