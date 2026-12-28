// GestureEngine.swift
// Macht aus Fingerkontakten macOS-taugliche Aktionen. Alle Schwellen sind in Millimetern auf dem Glas
// angegeben, damit sich die Gesten bei jeder eingestellten Auflösung gleich anfühlen.

import Foundation

public final class GestureEngine {
    public var settings: GestureSettings
    /// Bildschirmgröße in Punkten und Maßstab, bei jeder Änderung der Anzeige neu setzen.
    public var screen: TSize
    public var pointsPerMM: Double
    /// Fragt die Umgebung, was an dieser Stelle liegt. Wird erst gefragt, wenn der Finger sich bewegt.
    public var surfaceAt: (TPoint) -> Surface = { _ in .scroll }

    // Schwellen in Millimetern bzw. Sekunden
    let slopMM = 2.5
    let edgeMM = 4.0, edgeTriggerMM = 10.0, bottomSideTriggerMM = 18.0
    let doubleTapTime = 0.32, doubleTapMM = 9.0, liftDebounce = 0.025
    let momentumTau = 0.5, momentumMin = 60.0, momentumMax = 9000.0

    private enum Edge { case none, left, right, top, bottom, topRight }
    private enum State: Equatable {
        case idle, pressed, held, scrolling, dragging, zooming, edge, multi
        case drain          // Geste ist erledigt, warten bis alle Finger weg sind
    }

    private var state = State.idle
    private var start = TPoint.zero, last = TPoint.zero, startTime = 0.0
    private var edge = Edge.none
    private var tapCount = 0, lastTapTime = -10.0, lastTapPoint = TPoint.zero
    private var followsTap = false, caughtMomentum = false
    private var liftAt: Double?
    private var fx = OneEuro(), fy = OneEuro(), lastFrameTime = 0.0
    private var jump = JumpGuard()
    private var samples: [(t: Double, p: TPoint)] = []

    private var velocity = TPoint.zero, momentumAt = TPoint.zero, momentumTime = 0.0
    private var coasting = false, momentumStarted = false

    private struct Multi {
        var count = 0, maxCount = 0, center = TPoint.zero, spread = 0.0
        var origin = TPoint.zero, originSpread = 0.0, startTime = 0.0
        enum Mode { case undecided, scroll, zoom, done }
        var mode = Mode.undecided
    }
    private var multi = Multi()

    public init(settings: GestureSettings = .init(), screen: TSize, pointsPerMM: Double) {
        self.settings = settings; self.screen = screen; self.pointsPerMM = pointsPerMM
    }

    /// Solange das gilt, muss `tick` regelmäßig aufgerufen werden (Halten, Nachlauf, Entprellen).
    public var needsTick: Bool { state != .idle || coasting }

    // MARK: Eingaben

    /// Ein neuer Stand der Finger, in Bildschirmpunkten relativ zur linken oberen Ecke.
    public func update(_ contacts: [Contact], at t: Double) -> [TouchAction] {
        var out: [TouchAction] = []
        if contacts.count >= 2 || state == .multi {
            updateMulti(contacts, at: t, &out)
        } else if let c = contacts.first {
            if state == .idle { touchDown(c.point, at: t, &out) } else { touchMove(c.point, at: t, &out) }
        } else {
            touchUp(at: t, &out)
        }
        return out
    }

    /// Zeitgesteuerte Übergänge, am besten im Takt des Bildschirms.
    public func tick(at t: Double) -> [TouchAction] {
        var out: [TouchAction] = []
        if let l = liftAt, t - l >= liftDebounce { finishLift(at: l, &out) }
        if state == .pressed, liftAt == nil, t - startTime >= settings.holdTime {
            state = .held
            out.append(.holdBegan(start))
        } else if state == .held, liftAt == nil, t - startTime >= settings.holdTime * 2 {
            out.append(.holdEnded)
            out.append(.secondaryTap(start))
            state = .drain
        }
        coast(at: t, &out)
        return out
    }

    /// Bricht alles sauber ab, zum Beispiel wenn der Monitor abgezogen wird. Keine Maustaste bleibt hängen.
    public func cancel() -> [TouchAction] {
        var out: [TouchAction] = []
        switch state {
        case .dragging: out.append(.dragEnded(last))
        case .scrolling: out.append(.scroll(.ended, at: last, dx: 0, dy: 0))
        case .zooming: out.append(.zoom(.ended, at: start, delta: 0))
        case .held: out.append(.holdEnded)
        case .multi:
            if multi.mode == .scroll { out.append(.scroll(.ended, at: multi.center, dx: 0, dy: 0)) }
            if multi.mode == .zoom { out.append(.zoom(.ended, at: multi.center, delta: 0)) }
        default: break
        }
        stopMomentum(&out)
        state = .idle; liftAt = nil; tapCount = 0
        return out
    }

    /// Der Finger ist woanders, als bisher gemeldet. Dort weitermachen, ohne den Sprung als Bewegung zu werten.
    public func relocate(to p: TPoint) {
        fx.reset(p.x); fy.reset(p.y); jump.reset(); samples = []
        last = p
        if state == .pressed || state == .held { start = p }
    }

    // MARK: Ein Finger

    private func mm(_ points: Double) -> Double { points / pointsPerMM }

    private func edgeZone(_ p: TPoint) -> Edge {
        let z = edgeMM * pointsPerMM
        if p.y < z { return p.x > screen.width - 30 * pointsPerMM ? .topRight : .top }
        if p.y > screen.height - z { return .bottom }
        if p.x < z { return .left }
        if p.x > screen.width - z { return .right }
        return .none
    }

    private func touchDown(_ p: TPoint, at t: Double, _ out: inout [TouchAction]) {
        caughtMomentum = coasting
        stopMomentum(&out)
        state = .pressed
        start = p; last = p; startTime = t; lastFrameTime = t; liftAt = nil
        edge = edgeZone(p)
        followsTap = !caughtMomentum && t - lastTapTime < doubleTapTime
            && mm(p.distance(to: lastTapPoint)) < doubleTapMM
        if !followsTap { tapCount = 0 }
        fx.reset(p.x); fy.reset(p.y)
        jump.reset(); _ = jump.check(p, at: t, pointsPerMM: pointsPerMM)
        samples = [(t, p)]
    }

    private func touchMove(_ raw: TPoint, at t: Double, _ out: inout [TouchAction]) {
        liftAt = nil                                   // kurzer Aussetzer, der Finger ist noch da
        let verdict = jump.check(raw, at: t, pointsPerMM: pointsPerMM)
        if verdict == .hold { return }
        if verdict == .rebased { fx.reset(raw.x); fy.reset(raw.y); samples = []; last = raw }
        let dt = t - lastFrameTime
        lastFrameTime = t
        let p = TPoint(x: fx.filter(raw.x, dt: dt), y: fy.filter(raw.y, dt: dt))

        switch state {
        case .pressed:
            if mm(p.distance(to: start)) > slopMM { beginMove(p, at: t, &out) }
        case .held:
            if mm(p.distance(to: start)) > slopMM {
                out.append(.holdEnded)
                beginDrag(p, clickCount: 1, &out)
            }
        case .scrolling:
            samples.append((t, p))
            emitScroll(to: p, .changed, &out)
        case .dragging:
            if p != last { out.append(.dragMoved(p)); last = p }
        case .zooming:
            let d = mm(p.y - last.y) * 0.015 * settings.zoomSpeed
            last = p
            if d != 0 { out.append(.zoom(.changed, at: start, delta: d)) }
        case .edge:
            last = p
            checkEdge(p, &out)
        default:
            break
        }
    }

    private func beginMove(_ p: TPoint, at t: Double, _ out: inout [TouchAction]) {
        let dx = p.x - start.x, dy = p.y - start.y
        if edgeWants(dx: dx, dy: dy) { state = .edge; last = p; checkEdge(p, &out); return }
        if followsTap && settings.doubleTapSlide != .off {
            if settings.doubleTapSlide == .zoom {
                state = .zooming; last = p
                out.append(.zoom(.began, at: start, delta: 0))
            } else {
                beginDrag(p, clickCount: tapCount + 1, &out)
            }
            tapCount = 0
            return
        }
        tapCount = 0
        if !settings.oneFingerScrolls || surfaceAt(start) == .drag {
            beginDrag(p, clickCount: 1, &out)
        } else {
            state = .scrolling
            // Den kleinen Totweg verschenken wir nicht, sonst ruckt der Inhalt beim Anfahren.
            last = p; samples = [(t, p)]
            out.append(.scroll(.began, at: start, dx: 0, dy: 0))
        }
    }

    private func beginDrag(_ p: TPoint, clickCount: Int, _ out: inout [TouchAction]) {
        state = .dragging
        out.append(.dragBegan(start, clickCount: clickCount))
        out.append(.dragMoved(p))
        last = p
    }

    private func emitScroll(to p: TPoint, _ phase: GesturePhase, _ out: inout [TouchAction]) {
        let dx = (p.x - last.x) * settings.scrollSpeed, dy = (p.y - last.y) * settings.scrollSpeed
        last = p
        if dx != 0 || dy != 0 { out.append(.scroll(phase, at: start, dx: dx, dy: dy)) }
    }

    // MARK: Ränder

    private func inward(dx: Double, dy: Double) -> (along: Double, across: Double) {
        switch edge {
        case .left: return (dx, abs(dy))
        case .right: return (-dx, abs(dy))
        case .top, .topRight: return (dy, abs(dx))
        case .bottom: return (-dy, abs(dx))
        case .none: return (0, 0)
        }
    }

    private func edgeWants(dx: Double, dy: Double) -> Bool {
        let i = inward(dx: dx, dy: dy), straight = i.along > i.across * 1.3
        switch edge {
        case .none: return false
        case .left: return straight && settings.edgeLeft != .none
        case .right: return straight && settings.edgeRight != .none
        case .top: return straight && settings.edgeTop != .none
        case .topRight: return straight && settings.cornerTopRight != .none
        case .bottom:
            if i.across > abs(i.along) * 1.3 {
                return (dx < 0 ? settings.edgeBottomLeft : settings.edgeBottomRight) != .none
            }
            return straight && settings.edgeBottomUp != .none
        }
    }

    private func checkEdge(_ p: TPoint, _ out: inout [TouchAction]) {
        let dx = p.x - start.x, dy = p.y - start.y
        let i = inward(dx: dx, dy: dy)
        var action: SystemAction?
        if edge == .bottom, mm(abs(dx)) > bottomSideTriggerMM, abs(dx) > abs(dy) {
            action = dx < 0 ? settings.edgeBottomLeft : settings.edgeBottomRight
        } else if mm(i.along) > edgeTriggerMM, i.along > i.across {
            switch edge {
            case .left: action = settings.edgeLeft
            case .right: action = settings.edgeRight
            case .top: action = settings.edgeTop
            case .topRight: action = settings.cornerTopRight
            case .bottom: action = settings.edgeBottomUp
            case .none: break
            }
        }
        if let a = action {
            if a != .none { out.append(.system(a)) }
            state = .drain; tapCount = 0
        }
    }

    // MARK: Loslassen

    private func touchUp(at t: Double, _ out: inout [TouchAction]) {
        switch state {
        case .idle: return
        case .scrolling, .dragging, .zooming:
            if liftAt == nil { liftAt = t }            // erst entprellen, siehe tick
        default: finishLift(at: t, &out)
        }
    }

    private func finishLift(at t: Double, _ out: inout [TouchAction]) {
        liftAt = nil
        let was = state
        state = .idle
        switch was {
        case .pressed:
            if caughtMomentum { return }               // Tippen hält den Nachlauf nur an
            tapCount += 1
            lastTapTime = t; lastTapPoint = start
            out.append(.tap(start, count: tapCount))
            if tapCount >= 3 { tapCount = 0; lastTapTime = -10 }
        case .held:
            out.append(.holdEnded)
            out.append(.secondaryTap(start))
        case .dragging:
            out.append(.dragEnded(last))
        case .zooming:
            out.append(.zoom(.ended, at: start, delta: 0))
        case .scrolling:
            out.append(.scroll(.ended, at: start, dx: 0, dy: 0))
            launchMomentum(at: t, from: start)
        default: break
        }
    }

    // MARK: Nachlauf

    private func launchMomentum(at t: Double, from p: TPoint) {
        guard settings.momentum, let end = samples.last, t - end.t < 0.06 else { return }
        let recent = samples.filter { end.t - $0.t <= 0.08 }
        guard let first = recent.first, end.t - first.t > 0.008 else { return }
        let dt = end.t - first.t, k = settings.scrollSpeed
        var v = TPoint(x: (end.p.x - first.p.x) / dt * k, y: (end.p.y - first.p.y) / dt * k)
        // Fast gerade Wischer laufen gerade weiter.
        if abs(v.x) < abs(v.y) * 0.35 { v.x = 0 } else if abs(v.y) < abs(v.x) * 0.35 { v.y = 0 }
        let speed = v.distance(to: .zero)
        guard speed > momentumMin else { return }
        let f = min(1, momentumMax / speed)
        velocity = TPoint(x: v.x * f, y: v.y * f)
        momentumAt = p; momentumTime = t; coasting = true; momentumStarted = false
    }

    private func coast(at t: Double, _ out: inout [TouchAction]) {
        guard coasting else { return }
        let dt = min(0.05, t - momentumTime)
        guard dt > 0 else { return }
        momentumTime = t
        let decay = exp(-dt / momentumTau), way = momentumTau * (1 - decay)
        let dx = velocity.x * way, dy = velocity.y * way
        velocity = TPoint(x: velocity.x * decay, y: velocity.y * decay)
        out.append(.momentum(momentumStarted ? .changed : .began, at: momentumAt, dx: dx, dy: dy))
        momentumStarted = true
        if velocity.distance(to: .zero) < 14 { stopMomentum(&out) }
    }

    private func stopMomentum(_ out: inout [TouchAction]) {
        if coasting && momentumStarted { out.append(.momentum(.ended, at: momentumAt, dx: 0, dy: 0)) }
        coasting = false; momentumStarted = false
    }

    // MARK: Mehrere Finger

    private func updateMulti(_ contacts: [Contact], at t: Double, _ out: inout [TouchAction]) {
        guard !contacts.isEmpty else {
            if state == .multi { endMulti(at: t, &out) } else { touchUp(at: t, &out) }
            return
        }
        // Handballen oder zweiter Finger während Ziehen und erledigter Geste stören nicht.
        if state == .dragging || state == .drain { return }

        let n = Double(contacts.count)
        let c = TPoint(x: contacts.reduce(0) { $0 + $1.point.x } / n, y: contacts.reduce(0) { $0 + $1.point.y } / n)
        let spread = 2 * contacts.reduce(0) { $0 + $1.point.distance(to: c) } / n

        if state != .multi {
            if state != .idle { out += cancel() } else { stopMomentum(&out) }
            state = .multi
            multi = Multi(count: contacts.count, maxCount: contacts.count, center: c, spread: spread,
                          origin: c, originSpread: spread, startTime: t)
            samples = []
            return
        }
        if contacts.count != multi.count {
            // Finger dazu oder weg: neu ansetzen, damit nichts springt.
            let more = contacts.count > multi.maxCount
            multi.count = contacts.count
            multi.maxCount = max(multi.maxCount, contacts.count)
            multi.center = c; multi.spread = spread
            if more && multi.mode == .undecided { multi.origin = c; multi.originSpread = spread }
            return
        }
        guard contacts.count >= 2 else { return }

        let move = TPoint(x: c.x - multi.origin.x, y: c.y - multi.origin.y)
        let moved = mm(move.distance(to: .zero)), grown = mm(spread - multi.originSpread)

        switch multi.mode {
        case .undecided where multi.maxCount == 2:
            if abs(grown) > 3, abs(grown) > moved {
                multi.mode = .zoom
                out.append(.zoom(.began, at: c, delta: 0))
            } else if moved > 2 {
                multi.mode = .scroll
                samples = [(t, c)]; start = c
                out.append(.scroll(.began, at: c, dx: 0, dy: 0))
            }
        case .undecided:
            var action: SystemAction?
            if multi.maxCount >= 4, abs(grown) > 14, abs(grown) > moved {
                action = grown > 0 ? settings.multiSpread : settings.multiPinch
            } else if moved > 11 {
                if abs(move.y) > abs(move.x) { action = move.y < 0 ? settings.multiUp : settings.multiDown }
                else { action = move.x < 0 ? settings.multiLeft : settings.multiRight }
            }
            if let a = action {
                multi.mode = .done
                if a != .none { out.append(.system(a)) }
            }
        case .scroll:
            samples.append((t, c))
            let k = settings.scrollSpeed, dx = (c.x - multi.center.x) * k, dy = (c.y - multi.center.y) * k
            if dx != 0 || dy != 0 { out.append(.scroll(.changed, at: start, dx: dx, dy: dy)) }
        case .zoom:
            let d = multi.spread > 1 ? (spread - multi.spread) / multi.spread * settings.zoomSpeed : 0
            if d != 0 { out.append(.zoom(.changed, at: multi.origin, delta: d)) }
        case .done: break
        }
        multi.center = c; multi.spread = spread
    }

    private func endMulti(at t: Double, _ out: inout [TouchAction]) {
        state = .idle
        switch multi.mode {
        case .undecided:
            if multi.maxCount == 2, t - multi.startTime < 0.35 { out.append(.secondaryTap(multi.origin)) }
        case .scroll:
            out.append(.scroll(.ended, at: start, dx: 0, dy: 0))
            launchMomentum(at: t, from: start)
        case .zoom: out.append(.zoom(.ended, at: multi.origin, delta: 0))
        case .done: break
        }
    }
}
