// ScreenMapper.swift
// Panel-Koordinaten (0…1, fest mit dem Glas verbunden) → Punkte auf dem Bildschirm.

import Foundation

public struct ScreenMapper: Equatable, Sendable {
    /// Linke obere Ecke des Bildschirms im globalen Koordinatensystem (y nach unten).
    public var origin: TPoint
    /// Größe des Bildschirms in Punkten, so wie macOS ihn gerade zeigt (also bereits gedreht).
    public var size: TSize
    /// Drehung des Bildinhalts in Grad: 0, 90, 180 oder 270.
    public var rotation: Int
    /// Physische Größe des Panels in Millimetern, ungedreht.
    public var panelMM: TSize

    public init(origin: TPoint, size: TSize, rotation: Int = 0, panelMM: TSize = AnmiteLayout.panelMM) {
        self.origin = origin; self.size = size; self.panelMM = panelMM
        self.rotation = ((rotation % 360) + 360) % 360
    }

    /// Punkte je Millimeter Glas.
    public var pointsPerMM: Double {
        let mmWidth = (rotation == 90 || rotation == 270) ? panelMM.height : panelMM.width
        return size.width / max(1, mmWidth)
    }

    /// Normalisierter Panelpunkt → Punkt relativ zur linken oberen Ecke des Bildschirms.
    public func local(_ p: TPoint) -> TPoint {
        let r: TPoint
        switch rotation {
        case 90: r = TPoint(x: 1 - p.y, y: p.x)
        case 180: r = TPoint(x: 1 - p.x, y: 1 - p.y)
        case 270: r = TPoint(x: p.y, y: 1 - p.x)
        default: r = p
        }
        // Der letzte Punkt gehört schon zum Nachbarbildschirm, deshalb knapp darunter bleiben.
        return TPoint(x: min(size.width - 1, max(0, r.x * size.width)),
                      y: min(size.height - 1, max(0, r.y * size.height)))
    }

    public func global(_ local: TPoint) -> TPoint {
        TPoint(x: origin.x + local.x, y: origin.y + local.y)
    }
}
