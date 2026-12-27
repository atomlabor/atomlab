// HoldRing.swift
// Kleiner Ring um den Finger: Ab jetzt zieht er, Loslassen öffnet das Kontextmenü.

import AppKit

final class HoldRing {
    private let size = 92.0
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: size, height: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.ignoresMouseEvents = true; p.level = .screenSaver; p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        let v = NSView(frame: p.frame); v.wantsLayer = true
        layer.path = CGPath(ellipseIn: CGRect(x: 6, y: 6, width: size - 12, height: size - 12), transform: nil)
        layer.lineWidth = 5; layer.frame = v.bounds
        layer.shadowOpacity = 0.35; layer.shadowRadius = 4; layer.shadowOffset = .zero
        v.layer?.addSublayer(layer); p.contentView = v
        return p
    }()
    private let layer = CAShapeLayer()

    func show(at p: CGPoint) {
        guard let main = NSScreen.screens.first else { return }
        let window = panel
        layer.strokeColor = NSColor.controlAccentColor.cgColor
        layer.fillColor = NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor
        window.setFrameOrigin(NSPoint(x: p.x - size / 2, y: main.frame.maxY - p.y - size / 2))
        window.orderFrontRegardless()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.55; grow.toValue = 1; grow.duration = 0.16; grow.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(grow, forKey: "grow")
    }
    func hide() { if panel.isVisible { panel.orderOut(nil) } }
}
