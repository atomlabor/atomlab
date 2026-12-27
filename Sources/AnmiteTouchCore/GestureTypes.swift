// GestureTypes.swift
// Was die Gestenerkennung ausgibt und was sich einstellen lässt.

import Foundation

public enum SystemAction: String, CaseIterable, Codable, Sendable {
    case none, missionControl, appExpose, spaceLeft, spaceRight, notificationCenter
    case controlCenter, showDesktop, apps, spotlight, back, forward
}

public enum GesturePhase: String, Codable, Sendable { case began, changed, ended }

public enum TouchAction: Equatable, Sendable {
    case tap(TPoint, count: Int)
    case secondaryTap(TPoint)
    case dragBegan(TPoint, clickCount: Int)
    case dragMoved(TPoint)
    case dragEnded(TPoint)
    /// Finger liegt auf und schiebt den Inhalt.
    case scroll(GesturePhase, at: TPoint, dx: Double, dy: Double)
    /// Nachlauf nach dem Loslassen.
    case momentum(GesturePhase, at: TPoint, dx: Double, dy: Double)
    case zoom(GesturePhase, at: TPoint, delta: Double)
    case system(SystemAction)
    /// Finger liegt lange genug still: Ab jetzt zieht er, Loslassen öffnet das Kontextmenü.
    case holdBegan(TPoint)
    case holdEnded
}

/// Was unter dem Finger liegt. Regler, Titelleisten und Scrollbalken werden gezogen statt gescrollt.
public enum Surface: String, Sendable { case scroll, drag }

public enum DoubleTapSlide: String, CaseIterable, Codable, Sendable { case zoom, select, off }

public struct GestureSettings: Codable, Equatable, Sendable {
    public var oneFingerScrolls = true
    public var momentum = true
    public var scrollSpeed = 1.0
    public var zoomSpeed = 1.0
    public var holdTime = 0.45
    public var doubleTapSlide = DoubleTapSlide.zoom

    public var edgeBottomUp = SystemAction.missionControl
    public var edgeBottomLeft = SystemAction.spaceRight
    public var edgeBottomRight = SystemAction.spaceLeft
    public var edgeLeft = SystemAction.back
    public var edgeRight = SystemAction.notificationCenter
    public var edgeTop = SystemAction.none
    public var cornerTopRight = SystemAction.controlCenter

    // Nur wirksam, wenn der Monitor wirklich mehrere Finger meldet.
    public var multiUp = SystemAction.missionControl
    public var multiDown = SystemAction.appExpose
    public var multiLeft = SystemAction.spaceRight
    public var multiRight = SystemAction.spaceLeft
    public var multiPinch = SystemAction.apps
    public var multiSpread = SystemAction.showDesktop

    public init() {}

    /// Fehlende Felder (ältere gespeicherte Einstellungen) fallen auf die Vorgabe zurück.
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ k: CodingKeys, _ into: inout T) { if let v = try? c.decode(T.self, forKey: k) { into = v } }
        read(.oneFingerScrolls, &oneFingerScrolls); read(.momentum, &momentum)
        read(.scrollSpeed, &scrollSpeed); read(.zoomSpeed, &zoomSpeed); read(.holdTime, &holdTime)
        read(.doubleTapSlide, &doubleTapSlide)
        read(.edgeBottomUp, &edgeBottomUp); read(.edgeBottomLeft, &edgeBottomLeft)
        read(.edgeBottomRight, &edgeBottomRight); read(.edgeLeft, &edgeLeft); read(.edgeRight, &edgeRight)
        read(.edgeTop, &edgeTop); read(.cornerTopRight, &cornerTopRight)
        read(.multiUp, &multiUp); read(.multiDown, &multiDown); read(.multiLeft, &multiLeft)
        read(.multiRight, &multiRight); read(.multiPinch, &multiPinch); read(.multiSpread, &multiSpread)
    }
}
