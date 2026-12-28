// SingleTouchTracker.swift
// Räumt den Ein-Finger-Datenstrom des WCH-Chips auf, bevor daraus Gesten werden.
//
// Im Mausmodus meldet der Chip nicht nur den Finger: Zwischendurch springt die Position um Zentimeter, der Finger
// gilt für einen Bericht als abgehoben, und nach dem Loslassen folgen noch bis zu einer Sekunde lang Berührungen,
// die es nie gab. Ungefiltert wären das Klicks an falschen Stellen und abgerissene Bewegungen.
// Das Verhalten ist im Projekt TouchNext (vipincr/touch-bridge) mit Aufzeichnungen belegt, siehe Tests.

import Foundation

public struct SingleTouchTracker {
    public enum Output: Equatable, Sendable {
        case touch(TPoint, at: Double)       // Finger liegt hier (Millimeter auf dem Glas)
        case moved(TPoint, at: Double)       // Finger ist hier, der Weg dorthin war aber nicht seiner
        case lift(at: Double)
    }

    // Abstände in Millimetern, Zeiten in Sekunden. Der Chip schickt etwa alle 17 ms einen Bericht.
    let near = 6.0, longestStep = 45.0, sameSpot = 15.0
    let quietLift = 0.05, stillLift = 0.15, movingLift = 0.25, stormSilence = 0.12
    let stormFrames = 10, stormTravel = 8.0, relocateFrames = 6

    private struct Frame { var t: Double, p: TPoint }
    private var down = false
    private var last = Frame(t: 0, p: .zero), velocity = TPoint.zero
    private var held: [Frame] = []           // noch nicht geglaubte Berichte
    private var liftSince: Double?, liftAtOrigin = false
    private var lastReport = -10.0, liftPoint: TPoint?, storm = false

    public init() {}

    /// Solange das gilt, muss `tick` weiterlaufen.
    public var needsTick: Bool { liftSince != nil || (!down && !storm && !held.isEmpty) }
    /// Zeitpunkt eines noch unbestätigten Loslassens. Bis dahin darf keine Haltezeit weiterzählen.
    public var pendingLift: Double? { liftSince }

    /// Stelle, an der vielleicht gerade ein Finger aufsetzt, aber noch nicht bestätigt ist.
    public var candidate: TPoint? { down ? nil : held.first?.p }

    public mutating func reset() { self = SingleTouchTracker() }

    /// `p` ist nil, wenn der Bericht „kein Finger“ meldet. `atOrigin`: Der Bericht nennt dabei die Stelle 0, 0.
    /// Folgt das auf ein gewöhnliches Loslassen, ist der Finger sicher weg.
    public mutating func feed(_ p: TPoint?, at t: Double, atOrigin: Bool = false) -> [Output] {
        var out = tick(at: t)
        if t - lastReport > stormSilence { storm = false; if !down { held = [] } }
        lastReport = t
        if let p { down ? follow(Frame(t: t, p: p), &out) : land(Frame(t: t, p: p), &out) }
        else if down {
            if let l = liftSince, !liftAtOrigin, atOrigin { out.append(finish(at: l)) }
            else if liftSince == nil { liftSince = t; liftAtOrigin = atOrigin }
        }
        else { touchAndGo(at: t, &out) }
        return out
    }

    public mutating func tick(at t: Double) -> [Output] {
        guard let l = liftSince else {
            // Ein ruhender Finger, zu dem gerade keine weiteren Berichte kommen.
            guard !down, !storm, let h = held.last, t - h.t >= 0.06 else { return [] }
            var out: [Output] = []
            accept(&out)
            return out
        }
        let patience = velocity.distance(to: .zero) > 40 ? movingLift : stillLift
        guard t - lastReport >= quietLift || t - l >= patience else { return [] }
        return [finish(at: l)]
    }

    private mutating func finish(at l: Double) -> Output {
        down = false; liftSince = nil; liftPoint = last.p; storm = true; held = []
        return .lift(at: l)
    }

    // MARK: Aufsetzen

    private mutating func land(_ f: Frame, _ out: inout [Output]) {
        guard f.p.x > 0.5 || f.p.y > 0.5 else { return }          // Ursprung meldet der Chip auch ohne Finger
        if let h = held.last, !continues(from: h, to: f, before: held.dropLast().last) { held = [] }
        held.append(f)
        if believable(lifted: false) { accept(&out) }
    }

    /// Antippen, das schon vorbei ist, bevor genug Berichte da waren.
    private mutating func touchAndGo(at t: Double, _ out: inout [Output]) {
        let lone = !storm && held.first.map { t - $0.t >= 0.035 } ?? false
        if lone || believable(lifted: true) { accept(&out); liftSince = t; liftAtOrigin = false } else { held = [] }
    }

    private func believable(lifted: Bool) -> Bool {
        guard let a = held.first, let b = held.last else { return false }
        if storm, let l = liftPoint, a.p.distance(to: l) > sameSpot {
            // Phantome bleiben auf der Zeile des Fingers. Wer sie quer verlässt, ist echt.
            return held.count >= stormFrames || (held.count >= 3 && abs(a.p.y - b.p.y) > stormTravel)
        }
        return held.count >= (lifted ? 2 : 3)
    }

    private mutating func accept(_ out: inout [Output]) {
        out += held.map { .touch($0.p, at: $0.t) }
        velocity = .zero
        for (a, b) in zip(held, held.dropFirst()) { track(from: a, to: b) }
        last = held[held.count - 1]; down = true; held = []; liftSince = nil
    }

    // MARK: Verfolgen

    private mutating func follow(_ f: Frame, _ out: inout [Output]) {
        let dt = min(0.06, max(0.004, f.t - last.t))
        let ahead = TPoint(x: last.p.x + velocity.x * dt, y: last.p.y + velocity.y * dt)
        let slack = near + 0.6 * velocity.distance(to: .zero) * dt
        if min(f.p.distance(to: ahead), f.p.distance(to: last.p)) <= slack {
            track(from: last, to: f); last = f; held = []; liftSince = nil
            out.append(.touch(f.p, at: f.t))
            return
        }
        guard f.p.x > 0.5 || f.p.y > 0.5 else { return }
        if let h = held.last, !continues(from: h, to: f, before: held.dropLast().last ?? last) { held = [] }
        held.append(f)

        if held.count == 2, leaves(last, held[0], held[1]) {
            // Schneller Wischer: Der zweite Schritt setzt den ersten fort.
            out += held.map { .touch($0.p, at: $0.t) }
            track(from: last, to: held[0]); track(from: held[0], to: held[1])
            last = held[1]; held = []; liftSince = nil
        } else if let l = liftSince, held.count >= 3 {
            // Losgelassen und woanders neu aufgesetzt.
            let next = held
            out.append(finish(at: l)); held = next
            if believable(lifted: false) { accept(&out) }
        } else if held.count >= relocateFrames {
            out.append(.moved(f.p, at: f.t))
            last = f; velocity = .zero; held = []; liftSince = nil
        }
    }

    private mutating func track(from a: Frame, to b: Frame) {
        let dt = max(0.004, b.t - a.t), k = 0.6
        velocity = TPoint(x: velocity.x + k * ((b.p.x - a.p.x) / dt - velocity.x), y: velocity.y + k * ((b.p.y - a.p.y) / dt - velocity.y))
    }

    /// Kann ein Finger so weitergehen? Kleine Schritte immer, große nur in der bisherigen Richtung.
    private func continues(from a: Frame, to b: Frame, before: Frame?) -> Bool {
        let d = b.p.distance(to: a.p)
        if d <= near { return true }
        guard let z = before, d <= longestStep else { return false }
        return aligned(TPoint(x: a.p.x - z.p.x, y: a.p.y - z.p.y), TPoint(x: b.p.x - a.p.x, y: b.p.y - a.p.y))
    }

    private func leaves(_ from: Frame, _ a: Frame, _ b: Frame) -> Bool {
        let s1 = TPoint(x: a.p.x - from.p.x, y: a.p.y - from.p.y), s2 = TPoint(x: b.p.x - a.p.x, y: b.p.y - a.p.y)
        return s1.distance(to: .zero) <= longestStep && s2.distance(to: .zero) > 2 && aligned(s1, s2)
    }

    private func aligned(_ u: TPoint, _ v: TPoint) -> Bool {
        let a = u.distance(to: .zero), b = v.distance(to: .zero)
        guard a > 1, b > 1 else { return false }
        return (u.x * v.x + u.y * v.y) / (a * b) > 0.8 && b < a * 3 && a < b * 4
    }
}
