// TouchFrame.swift
// Rohdaten des Panels → saubere Kontaktliste. Der A140W05T liefert am Mac zwei
// mögliche Report-Formate; beide werden hier zu einem einheitlichen Frame.

import Foundation

/// Ein einzelner Kontakt eines Frames.
public struct Contact: Equatable, Sendable {
    public var id: Int          // Contact-ID des Controllers (0…9)
    public var point: TPoint    // normalisiert 0…1
    public var down: Bool       // Tip-Switch
    public init(id: Int, point: TPoint, down: Bool) {
        self.id = id; self.point = point; self.down = down
    }
}

/// Ein Frame = alle gleichzeitig berührenden Kontakte zu einem Zeitpunkt.
public struct TouchFrame: Equatable, Sendable {
    public var contacts: [Contact]
    public init(contacts: [Contact]) { self.contacts = contacts }
    public var activeCount: Int { contacts.filter { $0.down }.count }
}

/// Logische Maxima des A140W05T (WCH 27C0:0859), aus dem HID-Report-Descriptor.
/// Werden zur Not aus dem Descriptor überschrieben; das sind die Standardwerte.
public enum AnmiteLayout {
    public static let xMax: Double = 16383
    public static let yMax: Double = 9599
    public static let maxContacts = 10

    /// Physische aktive Fläche des 14"-Panels (16:10), für mm-basierte Schwellen.
    public static let panelMM = TSize(width: 301.0, height: 188.0)

    // Report-IDs, die der Controller am Mac verwendet.
    public static let digitizerReportID: UInt8 = 0x0D   // 10-Finger (nur falls Firmware ihn je sendet)
    public static let mouseReportID: UInt8 = 0x07       // Single-Touch-Fallback (am Mac der Normalfall)
}

/// Wandelt rohe HID-Reports des A140W05T in TouchFrames. Rein funktional und
/// damit vollständig testbar – keine IOKit-Abhängigkeit.
public struct AnmiteReportParser {
    public var xMax: Double
    public var yMax: Double
    public init(xMax: Double = AnmiteLayout.xMax, yMax: Double = AnmiteLayout.yMax) {
        self.xMax = xMax; self.yMax = yMax
    }

    private func norm(_ x: Int, _ y: Int) -> TPoint {
        TPoint(x: min(1, max(0, Double(x) / xMax)),
               y: min(1, max(0, Double(y) / yMax)))
    }

    /// Digitizer-Report 0x0D: je Finger 5 Byte
    /// [tip(bit0)|id(bits4-7)] [xLo xHi] [yLo yHi], danach Scan-Time(2) + ContactCount(1).
    /// `report` enthält das Report-ID-Byte an Position 0.
    public func parseDigitizer(_ report: [UInt8]) -> TouchFrame? {
        guard report.first == AnmiteLayout.digitizerReportID else { return nil }
        var contacts: [Contact] = []
        let slotSize = 5
        let header = 1
        // Contact-Count steht am Ende; wie viele Slots tatsächlich belegt sind.
        let maxSlots = (report.count - header - 3) / slotSize
        let count = min(maxSlots, AnmiteLayout.maxContacts)
        for i in 0..<count {
            let b = header + i * slotSize
            guard b + 4 < report.count else { break }
            let tip = (report[b] & 0x01) != 0
            let id = Int(report[b] >> 4)
            let x = Int(report[b + 1]) | (Int(report[b + 2]) << 8)
            let y = Int(report[b + 3]) | (Int(report[b + 4]) << 8)
            if tip { contacts.append(Contact(id: id, point: norm(x, y), down: true)) }
        }
        return TouchFrame(contacts: contacts)
    }

    /// Maus-Report 0x07 (am Mac der Normalfall): [07] [Tasten] [xLo xHi] [yLo yHi] [Rad]
    /// Taste 1 = Berührung. Es gibt immer höchstens einen Finger (id 0).
    public func parseMouse(_ report: [UInt8]) -> TouchFrame? {
        guard report.first == AnmiteLayout.mouseReportID, report.count >= 6 else { return nil }
        guard report[1] & 0x01 != 0 else { return TouchFrame(contacts: []) }
        let x = Int(report[2]) | (Int(report[3]) << 8)
        let y = Int(report[4]) | (Int(report[5]) << 8)
        return TouchFrame(contacts: [Contact(id: 0, point: norm(x, y), down: true)])
    }

    /// Erkennt am Report-ID-Byte automatisch das Format.
    public func parse(_ report: [UInt8]) -> TouchFrame? {
        switch report.first {
        case AnmiteLayout.digitizerReportID: return parseDigitizer(report)
        case AnmiteLayout.mouseReportID:     return parseMouse(report)
        default:                             return nil
        }
    }
}
