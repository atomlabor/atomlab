import AppKit

let app = NSApplication.shared
if CommandLine.arguments.contains("--selftest") {
    app.setActivationPolicy(.regular)
    let test = SelfTest()
    app.delegate = test
    withExtendedLifetime(test) { app.run() }
} else {
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
