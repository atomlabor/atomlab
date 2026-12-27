// SelfTest.swift
// Prüft die komplette Kette auf einem echten Mac: Rohberichte im Format des Monitors hinein, und am anderen Ende
// zählt ein Testfenster, welche Ereignisse macOS ihm wirklich zustellt. Aufruf: AnmiteTouch --selftest

import AnmiteTouchCore
import AppKit

final class SelfTest: NSObject, NSApplicationDelegate {
    private final class Probe: NSView {
        var log: [String] = [], scrolled = 0.0, coasted = 0.0, zoomed = 0.0, dragX = 0.0, lastPoint = NSPoint.zero
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { log.append("down\(e.clickCount)"); lastPoint = e.locationInWindow; dragX = 0 }
        override func mouseUp(with e: NSEvent) { log.append("up\(e.clickCount)") }
        override func rightMouseDown(with e: NSEvent) { log.append("right") }
        override func mouseDragged(with e: NSEvent) { dragX = e.locationInWindow.x - lastPoint.x; if log.last != "drag" { log.append("drag") } }
        override func scrollWheel(with e: NSEvent) {
            if e.momentumPhase == [] { scrolled += e.scrollingDeltaY } else { coasted += e.scrollingDeltaY }
            if e.phase == .began { log.append("scroll") }; if e.phase == .ended { log.append("scrollEnd") }
            if e.momentumPhase == .began { log.append("momentum") }; if e.momentumPhase == .ended { log.append("momentumEnd") }
        }
        override func magnify(with e: NSEvent) { zoomed += e.magnification; if e.phase == .began { log.append("zoom") }; if e.phase == .ended { log.append("zoomEnd") } }
        override func swipe(with e: NSEvent) { log.append("swipe\(Int(e.deltaX))") }
    }

    private let controller = TouchController(settings: AppSettings()), probe = Probe()
    private var window: NSWindow!, failures = 0, size = CGSize.zero

    func applicationDidFinishLaunching(_ n: Notification) {
        let screen = NSScreen.screens[0]
        size = screen.frame.size
        window = NSWindow(contentRect: screen.visibleFrame.insetBy(dx: 60, dy: 60), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = probe; window.level = .normal
        NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil); window.makeFirstResponder(probe)
        print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString), Bildschirm \(Int(size.width)) × \(Int(size.height)), Gerätesteuerung erlaubt: \(AXIsProcessTrusted())")
        controller.useForTesting(ScreenMapper(origin: .zero, size: TSize(width: size.width, height: size.height)))
        Task { @MainActor in
            await run()
            print(failures == 0 ? "SELBSTTEST BESTANDEN" : "SELBSTTEST: \(failures) Fehler")
            fflush(stdout); exit(failures == 0 ? 0 : 1)
        }
    }

    // Punkte sind Anteile des Bildschirms, so wie der Monitor sie als Rohwerte meldet.
    private func send(_ x: Double, _ y: Double, down: Bool) {
        let a = Int(x * AnmiteLayout.xMax), b = Int(y * AnmiteLayout.yMax)
        controller.receive([7, down ? 1 : 0, UInt8(a & 255), UInt8(a >> 8), UInt8(b & 255), UInt8(b >> 8), 0])
    }
    private func pause(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    @MainActor private func tap(_ x: Double, _ y: Double) async { send(x, y, down: true); await pause(0.05); send(x, y, down: false) }
    @MainActor private func slide(_ a: (Double, Double), _ b: (Double, Double), hold: Double = 0) async {
        send(a.0, a.1, down: true); await pause(max(0.02, hold))
        for i in 1...25 { let k = Double(i) / 25; send(a.0 + (b.0 - a.0) * k, a.1 + (b.1 - a.1) * k, down: true); await pause(0.01) }
        send(b.0, b.1, down: false)
    }
    @MainActor private func check(_ name: String, wait: Double, _ body: () async -> Void, _ ok: (Probe) -> Bool) async {
        probe.log = []; probe.scrolled = 0; probe.coasted = 0; probe.zoomed = 0; probe.dragX = 0
        await body(); await pause(wait)
        let good = ok(probe)
        if !good { failures += 1 }
        print("\(good ? "ok    " : "FEHLER") \(name): \(probe.log.joined(separator: " ")) scroll=\(Int(probe.scrolled)) nachlauf=\(Int(probe.coasted)) zoom=\(String(format: "%.2f", probe.zoomed)) zug=\(Int(probe.dragX))")
    }

    @MainActor private func run() async {
        await pause(1.2)
        await check("Tippen", wait: 0.5, { await tap(0.5, 0.5) }) { $0.log == ["down1", "up1"] }
        await check("Doppeltippen", wait: 0.6, { await tap(0.5, 0.5); await pause(0.1); await tap(0.5, 0.5) }) { $0.log == ["down1", "up1", "down2", "up2"] }
        await check("Halten = Kontextmenü", wait: 0.6, { send(0.5, 0.5, down: true); await pause(0.6); send(0.5, 0.5, down: false) }) { $0.log == ["right"] }
        await check("Scrollen mit Nachlauf", wait: 3.5, { await slide((0.5, 0.6), (0.5, 0.4)) }) {
            $0.log == ["scroll", "scrollEnd", "momentum", "momentumEnd"] && $0.scrolled < -100 && $0.coasted < -100
        }
        await check("Halten und ziehen", wait: 0.6, { await slide((0.4, 0.5), (0.6, 0.5), hold: 0.6) }) {
            $0.log == ["down1", "drag", "up1"] && abs($0.dragX - self.size.width * 0.2) < 25
        }
        await check("Doppeltippen und schieben = Zoom", wait: 0.6, { await tap(0.5, 0.4); await pause(0.1); await slide((0.5, 0.4), (0.5, 0.6)) }) {
            $0.log == ["down1", "up1", "zoom", "zoomEnd"] && $0.zoomed > 0.3
        }
        await check("Zurück vom linken Rand", wait: 0.6, { await slide((0.004, 0.5), (0.2, 0.5)) }) { $0.log.first?.hasPrefix("swipe") == true }
        await surfaces()
        await background()
        await system()
        if CommandLine.arguments.contains("--diagnose-menubar") { await menubarDiagnosis() }
    }

    private func report(_ name: String, _ good: Bool, _ detail: String) {
        if !good { failures += 1 }
        print("\(good ? "ok    " : "FEHLER") \(name): \(detail)"); fflush(stdout)
    }
    /// Punkt eines Fensters (Koordinaten von macOS, y nach oben) als Anteil des Bildschirms.
    private func share(_ p: NSPoint) -> (Double, Double) { (p.x / size.width, (size.height - p.y) / size.height) }

    /// Titelleiste, Regler und Fensterkante müssen sofort ziehen, ohne vorheriges Halten.
    @MainActor private func surfaces() async {
        window.orderOut(nil)
        let w = NSWindow(contentRect: NSRect(x: 200, y: 250, width: 420, height: 260), styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.title = "Prüfung"
        let slider = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
        slider.frame = NSRect(x: 60, y: 110, width: 300, height: 30); w.contentView?.addSubview(slider)
        w.makeKeyAndOrderFront(nil); await pause(0.8)

        let knob = w.convertPoint(toScreen: NSPoint(x: 72, y: 125)), a = share(knob)
        await slide(a, (a.0 + 150 / size.width, a.1)); await pause(0.5)
        report("Regler ziehen", slider.doubleValue > 0.3, String(format: "Wert %.2f", slider.doubleValue))

        var f = w.frame
        let bar = share(NSPoint(x: f.midX + 60, y: f.maxY - 14))
        await slide(bar, (bar.0 + 0.1, bar.1 + 0.05)); await pause(0.6)
        report("Fenster an der Titelleiste schieben", abs(w.frame.minX - f.minX - size.width * 0.1) < 20, "verschoben um \(Int(w.frame.minX - f.minX)), \(Int(f.minY - w.frame.minY))")

        f = w.frame
        let edge = share(NSPoint(x: f.maxX + 5, y: f.midY))
        await slide(edge, (edge.0 + 0.08, edge.1)); await pause(0.6)
        report("Fensterkante 5 Punkte daneben greifen", w.frame.width - f.width > 40, "Breite \(Int(f.width)) → \(Int(w.frame.width))")
        w.close()
    }

    /// Ein Tippen in das Fenster einer anderen App holt sie nach vorn.
    @MainActor private func background() async {
        let url = URL(fileURLWithPath: "/System/Applications/Calculator.app"), cfg = NSWorkspace.OpenConfiguration()
        guard let calc = try? await NSWorkspace.shared.openApplication(at: url, configuration: cfg) else { return report("App im Hintergrund", false, "Rechner startet nicht") }
        await pause(3)
        window.setFrame(NSRect(x: 20, y: 90, width: 260, height: 200), display: true)
        NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil); await pause(1)
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] ?? []
        guard let info = list.first(where: { $0[kCGWindowOwnerPID as String] as? pid_t == calc.processIdentifier && $0[kCGWindowLayer as String] as? Int == 0 }),
              let b = info[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return report("App im Hintergrund", false, "kein Fenster") }
        let before = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
        await tap((r.maxX - 40) / size.width, (r.minY + 90) / size.height); await pause(1)
        let after = NSWorkspace.shared.frontmostApplication
        report("Fenster im Hintergrund antippen", after?.processIdentifier == calc.processIdentifier && before != after?.localizedName, "\(before) → \(after?.localizedName ?? "?")")
        calc.terminate(); await pause(0.5)
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SHOTS"] else { return }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "\(dir)/\(name).png"]
        try? p.run(); p.waitUntilExit()
    }

    /// Randgesten. Der Wechsel der Spaces lässt sich messen, der Rest wird fotografiert.
    @MainActor private func system() async {
        window.collectionBehavior = [.fullScreenPrimary]
        NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil)
        window.toggleFullScreen(nil); await pause(3)
        let here = window.isOnActiveSpace
        await slide((0.3, 0.996), (0.7, 0.992)); await pause(2)
        let left = window.isOnActiveSpace
        await slide((0.7, 0.996), (0.3, 0.992)); await pause(2)
        report("Spaces am unteren Rand wechseln", here && !left && window.isOnActiveSpace, "Vollbild \(here) → \(left) → \(window.isOnActiveSpace)")
        window.toggleFullScreen(nil); await pause(2.5)

        let esc = { [self] in controller.injector.key(53, []) }
        await slide((0.5, 0.996), (0.5, 0.7)); await pause(1.5); shot("missionControl"); esc(); await pause(1.2)
        await slide((0.996, 0.5), (0.8, 0.5)); await pause(1.5); shot("notificationCenter"); await tap(0.3, 0.5); await pause(1)
        await slide((0.98, 0.004), (0.98, 0.3)); await pause(1.5); shot("controlCenter"); esc(); await pause(1)
        for a in [SystemAction.appExpose, .showDesktop, .apps, .spotlight] {
            controller.injector.perform(a, at: CGPoint(x: size.width / 2, y: size.height / 2)); await pause(1.8); shot(a.rawValue)
            if a == .showDesktop || a == .appExpose { controller.injector.perform(a, at: CGPoint(x: 400, y: 400)) } else { esc() }
            await pause(1.4)
        }
    }

    /// Fenster der Systemprozesse, die gerade auf dem Bildschirm sind.
    private func systemWindows() -> [String] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w in
            guard let o = w[kCGWindowOwnerName as String] as? String, ["Control Center", "Notification Center", "Spotlight", "Dock"].contains(o),
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.height > 60 else { return nil }
            return "\(o) \(Int(r.width))x\(Int(r.height))@\(Int(r.minX)),\(Int(r.minY)) L\(w[kCGWindowLayer as String] ?? "?")"
        }
    }

    @MainActor private func menubarDiagnosis() async {
        for (bundle, extra) in [("com.apple.controlcenter", "AXExtrasMenuBar"), ("com.apple.Spotlight", "AXExtrasMenuBar"), ("com.apple.systemuiserver", "AXExtrasMenuBar")] {
            for i in MenuBarExtra.items(bundle: bundle, attribute: extra) { print("  \(bundle): \(i.id) \(i.frame)") }
        }
        print("  Ruhezustand: \(systemWindows())")
        let c = CGPoint(x: size.width / 2, y: size.height / 2), esc = { [self] in controller.injector.key(53, []) }
        for id in ["clock", "controlcenter", "spotlight"] {
            let r = MenuBarExtra.press(id); await pause(1.5)
            print("  \(id) AXPress=\(r): \(systemWindows())"); shot("d-\(id)-press"); esc(); await pause(0.8); controller.injector.tap(c, count: 1); await pause(1)
            if let f = MenuBarExtra.find(id)?.frame {
                controller.injector.tap(CGPoint(x: f.midX, y: f.midY), count: 1); await pause(1.5)
                print("  \(id) Klick: \(systemWindows())"); shot("d-\(id)-klick"); esc(); await pause(0.8); controller.injector.tap(c, count: 1); await pause(1)
            }
            let k: (CGKeyCode, CGEventFlags) = id == "clock" ? (45, .maskSecondaryFn) : id == "controlcenter" ? (8, .maskSecondaryFn) : (49, .maskCommand)
            controller.injector.key(k.0, k.1); await pause(1.5)
            print("  \(id) Taste: \(systemWindows())"); shot("d-\(id)-taste"); esc(); await pause(0.8); controller.injector.tap(c, count: 1); await pause(1)
        }
        fflush(stdout)
    }
}
