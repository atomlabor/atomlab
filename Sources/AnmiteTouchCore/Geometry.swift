// Geometry.swift
// Plattformneutrale Geometrie – bewusst ohne CoreGraphics, damit der Kern
// auch unter Linux (CI, Tests) kompiliert. Auf dem Mac wird 1:1 nach CGPoint
// gebrückt.

import Foundation

/// Ein Punkt in normalisierten Touch-Koordinaten (0…1 über die aktive Fläche).
public struct TPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
    public static let zero = TPoint(x: 0, y: 0)
}

public struct TSize: Equatable, Sendable {
    public var width: Double
    public var height: Double
    public init(width: Double, height: Double) { self.width = width; self.height = height }
}

public extension TPoint {
    /// Euklidische Distanz zweier normalisierter Punkte, umgerechnet auf
    /// Millimeter anhand der physischen Panelgröße. So ist eine Schwelle
    /// (z. B. „2 mm“) auf einem nicht-quadratischen Panel richtig.
    func distanceMM(to other: TPoint, panel: TSize) -> Double {
        let dxmm = (x - other.x) * panel.width
        let dymm = (y - other.y) * panel.height
        return (dxmm * dxmm + dymm * dymm).squareRoot()
    }

    func distance(to other: TPoint) -> Double {
        let dx = x - other.x, dy = y - other.y
        return (dx * dx + dy * dy).squareRoot()
    }
}
