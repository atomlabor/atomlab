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
        window = NSWindow(contentRect: screen.visibleFrame.insetBy(dx: 60, dy: 60), styleMask: [.titled], backing: .buffered, defer: false)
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
    }
}
