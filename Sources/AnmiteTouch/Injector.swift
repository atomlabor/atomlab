// Injector.swift
// Übersetzt Touch-Aktionen in die Ereignisse, die Maus und Trackpad erzeugen würden.

import AppKit
import AnmiteTouchCore

final class Injector {
    /// Zeiger nach der Berührung wieder dorthin setzen, wo die Maus ihn gelassen hat.
    var returnPointer = true
    /// Fenster unter dem Finger zuerst nach vorn holen, damit schon das erste Tippen wirkt.
    var raiseOnTap = true

    private let source = CGEventSource(stateID: .hidSystemState)
    private var home: CGPoint?
    private var homeTimer: DispatchWorkItem?
    private var buttonDown = false, dragClicks: Int64 = 1, dragPoint = CGPoint.zero
    private var restX = 0.0, restY = 0.0
    /// Welcher Weg zuletzt ein Systemfenster geöffnet hat, für den Selbsttest.
    private(set) var lastPanelWay = "", panelLog: [String] = []

    init() { source?.localEventsSuppressionInterval = 0 }

    // MARK: Zeiger

    private func borrowPointer(to p: CGPoint) {
        homeTimer?.cancel()
        if home == nil { home = CGEvent(source: nil)?.location }
        mouse(.mouseMoved, p)
    }

    /// Nach dem Ende einer Geste aufrufen.
    func releasePointer(after delay: Double = 0.18) {
        homeTimer?.cancel()
        guard let h = home else { return }
        guard returnPointer else { home = nil; return }
        let work = DispatchWorkItem { [weak self] in
            self?.home = nil
            CGWarpMouseCursorPosition(h)
            CGAssociateMouseAndMouseCursorPosition(1)      // hebt die kurze Sperre nach dem Versetzen auf
        }
        homeTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func mouse(_ type: CGEventType, _ p: CGPoint, button: CGMouseButton = .left, clicks: Int64 = 0) {
        guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: button) else { return }
        e.setIntegerValueField(.mouseEventClickState, value: clicks)
        if type == .leftMouseDragged {
            e.setIntegerValueField(.mouseEventDeltaX, value: Int64((p.x - dragPoint.x).rounded()))
            e.setIntegerValueField(.mouseEventDeltaY, value: Int64((p.y - dragPoint.y).rounded()))
        }
        e.post(tap: .cghidEventTap)
    }

    // MARK: Klicks

    func tap(_ p: CGPoint, count: Int) {
        let delay = count == 1 && raiseOnTap && raiseWindow(at: p) ? 0.07 : 0
        borrowPointer(to: p)
        let click = { [self] in
            mouse(.leftMouseDown, p, clicks: Int64(count))
            mouse(.leftMouseUp, p, clicks: Int64(count))
            releasePointer()
        }
        if delay > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: click) } else { click() }
    }

    func secondaryTap(_ p: CGPoint) {
        borrowPointer(to: p)
        mouse(.rightMouseDown, p, button: .right, clicks: 1)
        mouse(.rightMouseUp, p, button: .right, clicks: 1)
        releasePointer(after: 0.35)
    }

    /// true, wenn ein Fenster einer anderen App nach vorn geholt wurde.
    private func raiseWindow(at p: CGPoint) -> Bool {
        guard let w = Windows.topmost(near: p), w.pid != getpid(),
              w.pid != NSWorkspace.shared.frontmostApplication?.processIdentifier else { return false }
        let app = AXUIElementCreateApplication(w.pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        var hit: AXUIElement?
        if AXUIElementCopyElementAtPosition(app, Float(p.x), Float(p.y), &hit) == .success, let hit {
            var win: CFTypeRef?
            if AXUIElementCopyAttributeValue(hit, kAXWindowAttribute as CFString, &win) == .success, let win,
               CFGetTypeID(win) == AXUIElementGetTypeID() {
                AXUIElementPerformAction(win as! AXUIElement, kAXRaiseAction as CFString)
            }
        }
        return AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue) == .success
    }

    // MARK: Ziehen

    func dragBegan(_ p: CGPoint, clickCount: Int) {
        borrowPointer(to: p)
        dragClicks = Int64(clickCount); dragPoint = p; buttonDown = true
        mouse(.leftMouseDown, p, clicks: dragClicks)
    }
    func dragMoved(_ p: CGPoint) {
        guard buttonDown else { return }
        mouse(.leftMouseDragged, p, clicks: dragClicks)
        dragPoint = p
    }
    func dragEnded(_ p: CGPoint) {
        guard buttonDown else { return }
        buttonDown = false
        mouse(.leftMouseUp, p, clicks: dragClicks)
        releasePointer()
    }

    // MARK: Scrollen und Zoomen

    func scroll(_ phase: GesturePhase, momentum: Bool, at p: CGPoint, dx: Double, dy: Double) {
        if phase == .began && !momentum { borrowPointer(to: p); restX = 0; restY = 0 }
        homeTimer?.cancel()
        // Ganze Bildpunkte senden und den Rest merken, sonst wandert der Inhalt dem Finger davon.
        restX += dx; restY += dy
        let ix = restX.rounded(.towardZero), iy = restY.rounded(.towardZero)
        restX -= ix; restY -= iy
        guard let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                              wheel1: Int32(iy), wheel2: Int32(ix), wheel3: 0) else { return }
        e.location = p
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        if momentum {
            e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: phase == .began ? 1 : phase == .changed ? 2 : 3)
        } else {
            e.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase == .began ? 1 : phase == .changed ? 2 : 4)
        }
        e.post(tap: .cghidEventTap)
        if phase == .ended { releasePointer(after: momentum ? 0.05 : 0.25) }
    }

    /// Zoomgeste des Trackpads. macOS hat dafür keine öffentliche Schnittstelle, die Feldnummern stammen
    /// aus der Beobachtung echter Trackpad-Ereignisse (siehe Danksagung im README).
    func zoom(_ phase: GesturePhase, at p: CGPoint, delta: Double) {
        if phase == .began { borrowPointer(to: p) }
        gesture(hidType: 8, phase: phase == .began ? 1 : phase == .changed ? 2 : 4, at: p) { $0.setDoubleValueField(CGEventField(rawValue: 113)!, value: delta) }
        if phase == .ended { releasePointer() }
    }

    /// Seitenwischen wie mit drei Fingern auf dem Trackpad: Zurück und Vorwärts in Safari, Finder und Co.
    func navigate(back: Bool, at p: CGPoint) {
        borrowPointer(to: p)
        gesture(hidType: 16, phase: 1, at: p) { $0.setIntegerValueField(CGEventField(rawValue: 115)!, value: back ? 4 : 8) }
        gesture(hidType: 16, phase: 4, at: p) { $0.setIntegerValueField(CGEventField(rawValue: 115)!, value: 0) }
        releasePointer()
    }

    private func gesture(hidType: Int64, phase: Int64, at p: CGPoint, _ fill: (CGEvent) -> Void) {
        guard let e = CGEvent(source: source) else { return }
        e.setIntegerValueField(CGEventField(rawValue: 55)!, value: 29)
        e.setIntegerValueField(CGEventField(rawValue: 110)!, value: hidType)
        e.setIntegerValueField(CGEventField(rawValue: 132)!, value: phase)
        e.location = p
        fill(e)
        e.post(tap: .cghidEventTap)
    }

    // MARK: Systemgesten

    func key(_ code: CGKeyCode, _ flags: CGEventFlags) {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
    }

    func perform(_ a: SystemAction, at p: CGPoint) {
        switch a {
        case .none: return
        case .back: navigate(back: true, at: p); return
        case .forward: navigate(back: false, at: p); return
        default: break
        }
        // Spaces, Mission Control und Mitteilungen erscheinen dort, wo der Zeiger steht.
        borrowPointer(to: p)
        let arrow: CGEventFlags = [.maskControl, .maskSecondaryFn, .maskNumericPad]
        switch a {
        case .missionControl: if !Dock.send("com.apple.expose.awake") { key(126, arrow) }
        case .appExpose: if !Dock.send("com.apple.expose.front.awake") { key(125, arrow) }
        case .showDesktop: if !Dock.send("com.apple.showdesktop.awake") { key(103, .maskSecondaryFn) }
        case .spaceLeft: key(123, arrow)
        case .spaceRight: key(124, arrow)
        case .notificationCenter:
            // Hier nicht nachfassen: Ein zweiter Versuch würde eine offene Mitteilungszentrale wieder schließen.
            if !MenuBarExtra.press("clock") { key(45, .maskSecondaryFn) }
        case .controlCenter: openPanel("controlcenter", 8, .maskSecondaryFn)
        case .spotlight: openPanel("spotlight", 49, .maskCommand)
        case .apps:
            let apps = URL(fileURLWithPath: "/System/Applications/Apps.app")
            if FileManager.default.fileExists(atPath: apps.path) { NSWorkspace.shared.open(apps) }
            else { _ = Dock.send("com.apple.launchpad.toggle") }
        case .none, .back, .forward: break
        }
        releasePointer(after: 0.6)
    }

    /// Welcher Weg zu Kontrollzentrum und Spotlight führt, ist je nach macOS verschieden.
    /// Deshalb der Reihe nach versuchen und jedes Mal nachsehen, ob wirklich etwas aufgegangen ist.
    private func openPanel(_ id: String, _ code: CGKeyCode, _ flags: CGEventFlags) {
        let before = MenuBarExtra.panels()
        var steps: [(String, () -> Bool)] = [
            ("Symbol", { MenuBarExtra.press(id) }),
            ("Klick", { [self] in
                guard let f = MenuBarExtra.find(id)?.frame, f.width > 1 else { return false }
                tap(CGPoint(x: f.midX, y: f.midY), count: 1); return true
            }),
            ("Taste", { [self] in key(code, flags); return true }),
        ]
        // Spotlight hat oft gar kein Symbol in der Menüleiste, dort ist die Taste der übliche Weg.
        if id == "spotlight" { steps.swapAt(0, 2) }
        func next(_ i: Int) {
            guard i < steps.count else { lastPanelWay = "\(id): nichts"; return }
            let worked = steps[i].1()
            panelLog.append("\(id) \(steps[i].0)=\(worked)")
            guard worked else { next(i + 1); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [self] in
                if MenuBarExtra.panels().subtracting(before).isEmpty { next(i + 1) } else { lastPanelWay = "\(id): \(steps[i].0)" }
            }
        }
        next(0)
    }
}

/// Mission Control und Verwandte direkt über das Dock auslösen. Das klappt auch dann, wenn die Tastenkürzel
/// in den Systemeinstellungen abgeschaltet sind. Fehlt die Funktion in einem macOS, bleibt die Tastatur.
private enum Dock {
    private typealias Send = @convention(c) (CFString, Int32) -> Void
    private static let call: Send? = {
        let path = "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"
        guard let h = dlopen(path, RTLD_LAZY), let s = dlsym(h, "CoreDockSendNotification") else { return nil }
        return unsafeBitCast(s, to: Send.self)
    }()
    static func send(_ name: String) -> Bool {
        guard let call else { return false }
        call(name as CFString, 0)
        return true
    }
}

/// Symbole des Systems in der Menüleiste (Uhr = Mitteilungszentrale, Kontrollzentrum, Spotlight).
enum MenuBarExtra {
    struct Item { let element: AXUIElement, id: String, frame: CGRect }

    static func items(bundle: String, attribute: String = "AXExtrasMenuBar") -> [Item] {
        guard let p = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { return [] }
        let app = AXUIElementCreateApplication(p.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let bar = value(app, attribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        return (value(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] ?? []).map { e in
            var pos = CGPoint.zero, size = CGSize.zero
            if let v = value(e, kAXPositionAttribute), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cgPoint, &pos) }
            if let v = value(e, kAXSizeAttribute), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cgSize, &size) }
            return Item(element: e, id: value(e, kAXIdentifierAttribute) as? String ?? "", frame: CGRect(origin: pos, size: size))
        }
    }

    static func find(_ id: String) -> Item? {
        for b in ["com.apple.controlcenter", "com.apple.Spotlight"] {
            if let i = items(bundle: b).first(where: { $0.id.lowercased().contains(id) || (id == "spotlight" && b.hasSuffix("Spotlight")) }) { return i }
        }
        return nil
    }

    /// Nummern der gerade sichtbaren Fenster von Kontrollzentrum, Mitteilungszentrale und Spotlight.
    static func panels() -> Set<Int> {
        let owners = Set(["com.apple.controlcenter", "com.apple.notificationcenterui", "com.apple.Spotlight"]
            .flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }.map(\.processIdentifier))
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return Set(list.compactMap { w in
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, owners.contains(pid), (w[kCGWindowAlpha as String] as? Double ?? 0) > 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.height > 60 else { return nil }
            return w[kCGWindowNumber as String] as? Int
        })
    }

    static func press(_ id: String) -> Bool {
        guard let i = find(id) else { return false }
        return AXUIElementPerformAction(i.element, kAXPressAction as CFString) == .success
    }

    private static func value(_ e: AXUIElement, _ a: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
    }
}
