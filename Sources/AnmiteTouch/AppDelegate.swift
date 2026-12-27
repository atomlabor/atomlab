import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let controller = TouchController()
    private var item: NSStatusItem!
    private var windows: [String: NSWindow] = [:]
    private var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ n: Notification) {
        // Zwei Exemplare würden sich gegenseitig den Monitor wegnehmen.
        if let id = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil); return
        }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu(); menu.delegate = self; item.menu = menu
        controller.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateIcon() }.store(in: &bag)
        controller.start()
        updateIcon()
        let args = CommandLine.arguments
        if args.contains("--settings") || !UserDefaults.standard.bool(forKey: "welcomed") {
            UserDefaults.standard.set(true, forKey: "welcomed")
            showSettings()
        }
        if args.contains("--touchtest") { showTest() }
    }

    func applicationWillTerminate(_ n: Notification) { controller.stop() }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { showSettings(); return true }

    private func updateIcon() {
        let s = controller.status
        let name = s.ready ? "hand.tap.fill" : s.waiting ? "hand.tap" : "exclamationmark.triangle"
        item?.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "Anmite Touch: \(s.title)")
        item?.button?.appearsDisabled = !controller.settings.enabled
        item?.button?.toolTip = "Anmite Touch: \(s.title)"
    }

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        let head = NSMenuItem(title: controller.status.title, action: nil, keyEquivalent: ""); head.isEnabled = false
        m.addItem(head)
        m.addItem(.separator())
        func add(_ t: String, _ sel: Selector, _ key: String = "", on: Bool? = nil) {
            let i = NSMenuItem(title: t, action: sel, keyEquivalent: key); i.target = self
            if let on { i.state = on ? .on : .off }
            m.addItem(i)
        }
        add("Touch verwenden", #selector(toggleEnabled), on: controller.settings.enabled)
        add("Mit einem Finger scrollen", #selector(toggleScroll), on: controller.settings.gestures.oneFingerScrolls)
        add("Beim Anmelden öffnen", #selector(toggleLogin), on: controller.launchAtLogin)
        m.addItem(.separator())
        add("Touch testen …", #selector(showTest))
        add("Einstellungen …", #selector(showSettings), ",")
        m.addItem(.separator())
        let quit = NSMenuItem(title: "Anmite Touch beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        m.addItem(quit)
    }

    @objc private func toggleEnabled() { controller.settings.enabled.toggle() }
    @objc private func toggleScroll() { controller.settings.gestures.oneFingerScrolls.toggle() }
    @objc private func toggleLogin() { controller.launchAtLogin.toggle() }

    @objc func showSettings() {
        open("settings", title: "Anmite Touch", size: NSSize(width: 560, height: 740), style: [.titled, .closable, .miniaturizable]) {
            SettingsView(controller: controller, openTest: { [weak self] in self?.showTest() })
        }
    }

    @objc func showTest() {
        open("test", title: "Touch testen", size: NSSize(width: 1100, height: 700), style: [.titled, .closable, .resizable]) { TouchTestView(controller: controller) }
        guard let w = windows["test"], let s = controller.display?.screen else { return }
        w.setFrame(s.visibleFrame, display: true)
        controller.wantsDebug = true
    }

    private func open<V: View>(_ id: String, title: String, size: NSSize, style: NSWindow.StyleMask, @ViewBuilder _ content: () -> V) {
        if windows[id] == nil {
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
            w.title = title; w.isReleasedWhenClosed = false; w.delegate = self
            w.contentView = NSHostingView(rootView: content()); w.setContentSize(size); w.center()
            windows[id] = w
        }
        NSApp.activate(ignoringOtherApps: true)
        windows[id]?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ n: Notification) {
        if n.object as? NSWindow === windows["test"] { controller.wantsDebug = false; windows["test"] = nil }
    }
}

extension TouchController {
    struct Status { var title: String, detail: String, ready = false, waiting = false }

    var status: Status {
        if !settings.enabled { return Status(title: "Touch ist aus", detail: "macOS behandelt den Monitor wieder selbst.", waiting: true) }
        if !canListen || hid.notPermitted { return Status(title: "Eingabeüberwachung fehlt", detail: "Ohne sie darf die App den Touchscreen nicht lesen.") }
        if !canPost { return Status(title: "Gerätesteuerung fehlt", detail: "Ohne sie darf die App nicht klicken und scrollen.") }
        if !hid.connected { return Status(title: "Warte auf den Monitor", detail: "Den Anmite mit einem USB-C-Kabel verbinden, das Bild und Daten überträgt.", waiting: true) }
        if display == nil { return Status(title: "Bildschirm wählen", detail: "Der Touchscreen ist da, aber es ist unklar, welcher Bildschirm dazugehört.") }
        if !hid.exclusive { return Status(title: "Eine andere App benutzt den Touchscreen", detail: "Touch Up, UPDD oder ähnliche Treiber beenden, sonst springt der Zeiger.") }
        return Status(title: "Touch ist bereit", detail: hid.multitouch ? "Der Monitor meldet mehrere Finger." : "Auf \(display!.name), mit einem Finger.", ready: true)
    }
}
