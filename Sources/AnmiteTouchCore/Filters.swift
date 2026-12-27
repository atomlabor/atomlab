// Filters.swift
// Glättung und Ausreißerschutz für den Ein-Finger-Datenstrom.

import Foundation

/// One-Euro-Filter: ruhige Finger werden geglättet, schnelle Bewegungen laufen fast ungebremst durch.
struct OneEuro {
    var minCutoff = 12.0, beta = 0.06
    private var value: Double?, slope = 0.0

    private func alpha(_ cutoff: Double, _ dt: Double) -> Double {
        let tau = 1 / (2 * Double.pi * cutoff)
        return 1 / (1 + tau / dt)
    }

    mutating func reset(_ v: Double) { value = v; slope = 0 }

    mutating func filter(_ v: Double, dt: Double) -> Double {
        guard let last = value, dt > 0 else { value = v; return v }
        let raw = (v - last) / dt
        slope += alpha(1.0, dt) * (raw - slope)
        let out = last + alpha(minCutoff + beta * abs(slope), dt) * (v - last)
        value = out
        return out
    }
}

/// Liegen mehrere Finger auf, springt der Ein-Finger-Strom des Monitors zwischen ihnen hin und her.
/// Solche Sprünge werden verworfen, bis die neue Stelle sich als stabil erweist.
public struct JumpGuard {
    public enum Verdict: Equatable { case ok, hold, rebased }
    public var maxSpeedMM = 3500.0, minJumpMM = 12.0, settle = 0.06
    private var good: (p: TPoint, t: Double)?
    private var candidate: (p: TPoint, since: Double)?

    public init() {}
    public mutating func reset() { good = nil; candidate = nil }

    public mutating func check(_ p: TPoint, at t: Double, pointsPerMM: Double) -> Verdict {
        guard let g = good else { good = (p, t); return .ok }
        let mm = p.distance(to: g.p) / pointsPerMM
        if mm < minJumpMM || mm / max(0.001, t - g.t) < maxSpeedMM {
            good = (p, t); candidate = nil
            return .ok
        }
        if let c = candidate, p.distance(to: c.p) / pointsPerMM < minJumpMM {
            if t - c.since >= settle { good = (p, t); candidate = nil; return .rebased }
        } else {
            candidate = (p, t)
        }
        return .hold
    }
}
