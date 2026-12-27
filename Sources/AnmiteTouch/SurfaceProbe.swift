// SurfaceProbe.swift
// Schaut über die Bedienungshilfen nach, was unter dem Finger liegt: Regler und Titelleisten werden gezogen,
// Fensterkanten in der Größe verändert, alles andere wird gescrollt.

import AppKit
import AnmiteTouchCore

final class SurfaceProbe {
    struct Result { var surface = Surface.scroll; var snap: CGPoint? }

    private let queue = DispatchQueue(label: "surface", qos: .userInteractive)
    private let lock = NSLock()
    private var latest: (id: Int, result: Result, done: DispatchSemaphore)?
    private var counter = 0
    private let system = AXUIElementCreateSystemWide()

    init() { AXUIElementSetMessagingTimeout(system, 0.08) }

    /// Beim Aufsetzen des Fingers starten, damit die Antwort da ist, sobald er sich bewegt.
    func begin(at p: CGPoint) {
        counter += 1
        let id = counter, done = DispatchSemaphore(value: 0)
        lock.withLock { latest = (id, Result(), done) }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        queue.async { [self] in
            let r = inspect(p, frontmost: front)
            lock.withLock { if latest?.id == id { latest?.result = r } }
            done.signal()
        }
    }

    func result() -> Result {
        guard let l = lock.withLock({ latest }) else { return Result() }
        if l.done.wait(timeout: .now() + 0.05) == .success { l.done.signal() }
        return lock.withLock { latest?.result ?? Result() }
    }

    private static let draggable: Set<String> = [
        "AXSlider", "AXScrollBar", "AXValueIndicator", "AXSplitter", "AXHandle", "AXGrowArea", "AXRuler", "AXRulerMarker",
        "AXMenu", "AXMenuItem", "AXMenuBar", "AXMenuBarItem",
    ]

    private func inspect(_ p: CGPoint, frontmost: pid_t?) -> Result {
        if let f = frontmost, let s = resizeSnap(p, pid: f) { return Result(surface: .drag, snap: s) }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(p.x), Float(p.y), &hit) == .success, let leaf = hit else { return Result() }
        var e = leaf, depth = 0
        while depth < 8 {
            AXUIElementSetMessagingTimeout(e, 0.08)
            let role = string(e, kAXRoleAttribute)
            if Self.draggable.contains(role) { return Result(surface: .drag) }
            // Leere Stelle in der Symbolleiste, Titeltext oder nackte Titelleiste bewegen das Fenster.
            if role == "AXToolbar" { return Result(surface: .drag) }
            if role == "AXWindow" {
                let top = point(e, kAXPositionAttribute)?.y ?? -.infinity
                return Result(surface: p.y - top < 38 ? .drag : .scroll)
            }
            if role == "AXScrollArea" || role == "AXWebArea" || role == "AXApplication" || role.isEmpty { return Result() }
            guard let up = element(e, kAXParentAttribute) else { return Result() }
            e = up; depth += 1
        }
        return Result()
    }

    /// Fensterkanten sind für Finger zu schmal. Wer bis zu 9 Punkte daneben greift, erwischt sie trotzdem.
    private func resizeSnap(_ p: CGPoint, pid: pid_t) -> CGPoint? {
        guard let w = Windows.topmost(near: p, margin: 9), w.pid == pid, w.frame.width > 120, w.frame.height > 80 else { return nil }
        let f = w.frame, near = 9.0
        var s = p, hit = false
        if abs(p.x - f.minX) < near { s.x = f.minX + 1; hit = true } else if abs(p.x - f.maxX) < near { s.x = f.maxX - 2; hit = true }
        if abs(p.y - f.maxY) < near { s.y = f.maxY - 2; hit = true }
        return hit ? s : nil
    }

    private func string(_ e: AXUIElement, _ a: String) -> String {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? (v as? String ?? "") : ""
    }
    private func element(_ e: AXUIElement, _ a: String) -> AXUIElement? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    private func point(_ e: AXUIElement, _ a: String) -> CGPoint? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success, let v, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(v as! AXValue, .cgPoint, &p) ? p : nil
    }
}

/// Oberstes gewöhnliches Fenster an einer Stelle.
enum Windows {
    struct Info { let pid: pid_t, frame: CGRect }

    static func topmost(near p: CGPoint, margin: CGFloat = 0) -> Info? {
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else { return nil }
        for w in list {
            guard w[kCGWindowLayer as String] as? Int == 0, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, r.insetBy(dx: -margin, dy: -margin).contains(p) else { continue }
            return Info(pid: pid, frame: r)
        }
        return nil
    }
}
