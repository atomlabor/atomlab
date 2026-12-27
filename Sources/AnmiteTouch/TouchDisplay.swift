// TouchDisplay.swift
// Findet den Bildschirm, der zum Touchpanel gehört.

import AppKit
import AnmiteTouchCore

struct TouchDisplay: Equatable, Identifiable {
    let id: CGDirectDisplayID, name: String, uuid: String

    var mapper: ScreenMapper {
        let b = CGDisplayBounds(id)
        return ScreenMapper(origin: TPoint(x: b.minX, y: b.minY), size: TSize(width: b.width, height: b.height),
                            rotation: Int(CGDisplayRotation(id).rounded()))
    }
    var isAnmite: Bool { name.uppercased().contains("ANMITE") || name.uppercased().contains("A140W05") }
    var isBuiltin: Bool { CGDisplayIsBuiltin(id) != 0 }
    var screen: NSScreen? { NSScreen.screens.first { Self.number($0) == id } }

    static func all() -> [TouchDisplay] {
        NSScreen.screens.compactMap { s in
            guard let id = number(s) else { return nil }
            let uuid = CGDisplayCreateUUIDFromDisplayID(id).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
            return TouchDisplay(id: id, name: s.localizedName, uuid: uuid ?? "\(id)")
        }
    }

    /// Reihenfolge: eigene Wahl, Bildschirm mit Anmite im Namen, einziger externer Bildschirm.
    /// Spiegelt der Monitor den eingebauten Bildschirm, gilt dessen Bild.
    static func find(preferred: String?) -> TouchDisplay? {
        let list = all()
        if let p = preferred, let d = list.first(where: { $0.uuid == p }) { return d }
        if let d = list.first(where: \.isAnmite) { return d }
        let external = list.filter { !$0.isBuiltin }
        if external.count == 1 { return external[0] }
        if external.isEmpty, let d = list.first, CGDisplayIsInMirrorSet(d.id) != 0 { return d }
        return nil
    }

    private static func number(_ s: NSScreen) -> CGDirectDisplayID? {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
