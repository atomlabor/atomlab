// TouchPipeline.swift
// Der ganze Weg vom Bericht des Monitors bis zur Aktion, ohne macOS und damit vollständig testbar.

import Foundation

public final class TouchPipeline {
    public let engine: GestureEngine
    public private(set) var mapper: ScreenMapper
    /// false schaltet die Bereinigung ab, nur zum Vergleichen in den Tests.
    public var cleansSingleTouch = true
    /// Bereinigte Finger in Bildschirmpunkten, für das Testfenster.
    public private(set) var contacts: [Contact] = []
    /// Ein neuer Finger setzt auf. Die App schaut dann schon nach, was darunter liegt.
    public var onLanding: (TPoint) -> Void = { _ in }

    private let parser = AnmiteReportParser()
    private var tracker = SingleTouchTracker()
    private var announced: TPoint?

    public init(settings: GestureSettings = .init(), mapper: ScreenMapper) {
        self.mapper = mapper
        engine = GestureEngine(settings: settings, screen: mapper.size, pointsPerMM: mapper.pointsPerMM)
    }

    public func use(_ m: ScreenMapper) { mapper = m; engine.screen = m.size; engine.pointsPerMM = m.pointsPerMM }
    public var needsTick: Bool { engine.needsTick || tracker.needsTick }

    /// nil, wenn der Bericht keine Berührung enthält (zum Beispiel vom Herstellerkanal).
    public func feed(_ report: [UInt8], at t: Double) -> [TouchAction]? {
        guard let frame = parser.parse(report) else { return nil }
        if report.first == AnmiteLayout.mouseReportID, cleansSingleTouch {
            let mm = frame.contacts.first.map { TPoint(x: $0.point.x * mapper.panelMM.width, y: $0.point.y * mapper.panelMM.height) }
            let out = apply(tracker.feed(mm, at: t, atOrigin: report[2...5].allSatisfy { $0 == 0 }))
            // Schon beim ersten Kontakt nachsehen lassen, was dort liegt. Bis er bestätigt ist, liegt die Antwort vor.
            if let c = tracker.candidate { announce(local(c)) }
            return out
        }
        return show(frame.contacts.map { Contact(id: $0.id, point: mapper.local($0.point), down: true) }, at: t)
    }

    public func tick(at t: Double) -> [TouchAction] {
        let out = apply(tracker.tick(at: t))
        // Hebt der Finger vielleicht gerade ab, darf daraus kein langes Halten werden.
        return out + engine.tick(at: min(t, tracker.pendingLift ?? t))
    }

    public func cancel() -> [TouchAction] { tracker.reset(); contacts = []; announced = nil; return engine.cancel() }

    private func announce(_ p: TPoint) {
        guard p != announced else { return }
        announced = p
        onLanding(p)
    }

    private func show(_ c: [Contact], at t: Double) -> [TouchAction] {
        if contacts.isEmpty, let first = c.first { announce(first.point) }
        if c.isEmpty { announced = nil }
        contacts = c
        return engine.update(c, at: t)
    }

    private func apply(_ outputs: [SingleTouchTracker.Output]) -> [TouchAction] {
        outputs.flatMap { o -> [TouchAction] in
            switch o {
            case .touch(let p, let t): return show([Contact(id: 0, point: local(p), down: true)], at: t)
            case .moved(let p, let t): engine.relocate(to: local(p)); return show([Contact(id: 0, point: local(p), down: true)], at: t)
            case .lift(let t): return show([], at: t)
            }
        }
    }

    private func local(_ mm: TPoint) -> TPoint {
        mapper.local(TPoint(x: mm.x / mapper.panelMM.width, y: mm.y / mapper.panelMM.height))
    }
}
