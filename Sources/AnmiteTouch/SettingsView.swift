import AnmiteTouchCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var controller: TouchController
    var openTest: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            StatusHeader(controller: controller, openTest: openTest)
            TabView {
                gestures.tabItem { Text("Gesten") }
                edges.tabItem { Text("Ränder") }
                display.tabItem { Text("Monitor") }
            }
            .padding([.horizontal, .bottom], 12)
        }
        .frame(width: 560, height: 740)
    }

    private var g: Binding<GestureSettings> { $controller.settings.gestures }

    private var gestures: some View {
        Form {
            Section("Ein Finger") {
                Toggle("Ziehen scrollt den Inhalt", isOn: g.oneFingerScrolls)
                Toggle("Nach dem Loslassen weiterlaufen lassen", isOn: g.momentum)
                LabeledSlider("Scrolltempo", value: g.scrollSpeed, range: 0.5...3, format: { $0.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "de"))) + "-fach" })
                Picker("Doppeltippen und schieben", selection: g.doubleTapSlide) {
                    Text("Zoomt").tag(DoubleTapSlide.zoom); Text("Wählt Text aus").tag(DoubleTapSlide.select); Text("Nichts").tag(DoubleTapSlide.off)
                }
                LabeledSlider("Zoomtempo", value: g.zoomSpeed, range: 0.4...2.5, format: { $0.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "de"))) + "-fach" })
                    .disabled(controller.settings.gestures.doubleTapSlide != .zoom)
            }
            Section {
                LabeledSlider("Halten erkennen nach", value: g.holdTime, range: 0.25...0.9, format: { $0.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "de"))) + " s" })
                Toggle("Ring um den Finger zeigen", isOn: $controller.settings.showHoldRing)
            } header: { Text("Halten") } footer: {
                Text("Halten und loslassen öffnet das Kontextmenü. Halten und bewegen zieht Dateien, Fenster und Markierungen.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Zeiger und Fenster") {
                Toggle("Zeiger danach zurücksetzen", isOn: $controller.settings.returnPointer)
                Toggle("Schon das erste Tippen wirkt in Fenstern im Hintergrund", isOn: $controller.settings.raiseOnTap)
            }
        }
        .formStyle(.grouped)
    }

    private var edges: some View {
        Form {
            Section {
                ActionPicker("Unten nach oben", g.edgeBottomUp)
                ActionPicker("Unten entlang nach links", g.edgeBottomLeft)
                ActionPicker("Unten entlang nach rechts", g.edgeBottomRight)
                ActionPicker("Von links herein", g.edgeLeft)
                ActionPicker("Von rechts herein", g.edgeRight)
                ActionPicker("Von oben herunter", g.edgeTop)
                ActionPicker("Von der Ecke oben rechts herunter", g.cornerTopRight)
            } header: { Text("Vom Bildschirmrand wischen") } footer: {
                Text("Der Finger startet ganz am Rand des Glases.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            if controller.hid.multitouch {
                Section("Drei oder vier Finger") {
                    ActionPicker("Nach oben", g.multiUp); ActionPicker("Nach unten", g.multiDown)
                    ActionPicker("Nach links", g.multiLeft); ActionPicker("Nach rechts", g.multiRight)
                    ActionPicker("Zusammenziehen", g.multiPinch); ActionPicker("Spreizen", g.multiSpread)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var display: some View {
        Form {
            Section("Bildschirm") {
                Picker("Touch gehört zu", selection: $controller.settings.displayUUID) {
                    Text("Automatisch").tag(String?.none)
                    ForEach(controller.displays, id: \.uuid) { Text($0.name).tag(String?.some($0.uuid)) }
                }
                if let d = controller.display {
                    LabeledContent("Aktuell", value: "\(d.name), \(Int(d.mapper.size.width)) × \(Int(d.mapper.size.height)) Punkte")
                }
            }
            Section("Touchscreen") {
                LabeledContent("Modell", value: "Anmite A140W05T")
                LabeledContent("Verbindung", value: controller.hid.connected ? (controller.hid.exclusive ? "Verbunden" : "Verbunden, aber nicht exklusiv") : "Nicht angeschlossen")
                LabeledContent("Finger gleichzeitig", value: !controller.hid.connected ? "–" : controller.hid.multitouch ? "bis zu 10" : "1")
                if let e = controller.hid.lastError { LabeledContent("Fehlercode", value: e) }
                Button("Neu verbinden") { controller.reopen() }
                Button(controller.recordingLeft > 0 ? "Zeichnet auf, noch \(controller.recordingLeft) s" : "Touch-Signale 20 Sekunden aufzeichnen") { controller.record() }
                    .disabled(!controller.hid.connected || controller.recordingLeft > 0)
            }
            Section("App") {
                Toggle("Touch verwenden", isOn: $controller.settings.enabled)
                Toggle("Beim Anmelden öffnen", isOn: Binding(get: { controller.launchAtLogin }, set: { controller.launchAtLogin = $0 }))
                Button("Alle Einstellungen zurücksetzen") { controller.settings = AppSettings() }
            }
        }
        .formStyle(.grouped)
    }
}

private struct StatusHeader: View {
    @ObservedObject var controller: TouchController
    var openTest: () -> Void

    var body: some View {
        let s = controller.status
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: s.ready ? "hand.tap.fill" : s.waiting ? "cable.connector" : "exclamationmark.triangle.fill")
                    .font(.system(size: 26)).frame(width: 38)
                    .foregroundStyle(s.ready ? Color.green : s.waiting ? Color.secondary : Color.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(.headline)
                    Text(s.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if s.ready { Button("Touch testen …", action: openTest) }
            }
            if !controller.canListen { permission("Eingabeüberwachung", "Privacy_ListenEvent") }
            if !controller.canPost { permission(accessibilityName, "Privacy_Accessibility") }
        }
        .padding(16)
    }

    /// Apple hat die Seite in macOS 27 zweimal umbenannt.
    private var accessibilityName: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        if v.majorVersion < 27 { return "Bedienungshilfen" }
        return v.majorVersion == 27 && v.minorVersion < 3 ? "Gerätesteuerung und Datenzugriff" : "System & App Protection Override"
    }

    private func permission(_ name: String, _ pane: String) -> some View {
        HStack {
            Text("„\(name)“ für Anmite Touch einschalten")
            Spacer()
            Button("Öffnen") {
                controller.updatePermissions(ask: true)
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct ActionPicker: View {
    let title: String
    @Binding var value: SystemAction
    init(_ t: String, _ v: Binding<SystemAction>) { title = t; _value = v }
    var body: some View {
        Picker(title, selection: $value) { ForEach(SystemAction.allCases, id: \.self) { Text($0.title).tag($0) } }
    }
}

private struct LabeledSlider: View {
    let title: String, range: ClosedRange<Double>, format: (Double) -> String
    @Binding var value: Double
    init(_ t: String, value: Binding<Double>, range: ClosedRange<Double>, format: @escaping (Double) -> String) {
        title = t; _value = value; self.range = range; self.format = format
    }
    var body: some View {
        LabeledContent(title) {
            HStack {
                Slider(value: $value, in: range).frame(width: 180).accessibilityLabel(title)
                Text(format(value)).monospacedDigit().foregroundStyle(.secondary).frame(width: 62, alignment: .trailing)
            }
        }
    }
}

/// Zeigt, wo der Monitor den Finger sieht und welche Geste die App daraus macht.
struct TouchTestView: View {
    @ObservedObject var controller: TouchController
    @State private var trail: [CGPoint] = []

    var body: some View {
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            ZStack(alignment: .topLeading) {
                Color(nsColor: .windowBackgroundColor)
                Canvas { ctx, size in
                    var grid = Path()
                    for x in stride(from: 0, through: size.width, by: 60) { grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height)) }
                    for y in stride(from: 0, through: size.height, by: 60) { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y)) }
                    ctx.stroke(grid, with: .color(.secondary.opacity(0.18)), lineWidth: 1)
                    var line = Path(); line.addLines(trail)
                    ctx.stroke(line, with: .color(.accentColor.opacity(0.5)), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    for f in controller.fingers {
                        let p = place(f.point, origin)
                        ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 34, y: p.y - 34, width: 68, height: 68)), with: .color(.accentColor), lineWidth: 4)
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(.accentColor))
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(controller.status.title).font(.title2.bold())
                    Text("Finger: \(controller.fingers.count)   Berichte pro Sekunde: \(controller.reportRate)").monospacedDigit().foregroundStyle(.secondary)
                    ForEach(Array(controller.recent.enumerated()), id: \.offset) { i, t in Text(t).font(.title3).opacity(1 - Double(i) * 0.15) }
                }
                .padding(24).allowsHitTesting(false)
            }
            .onChange(of: controller.fingers) { old, new in
                guard let f = new.first else { return }
                if old.isEmpty { trail = [] }
                trail.append(place(f.point, origin)); if trail.count > 600 { trail.removeFirst() }
            }
        }
    }

    /// Bildschirmpunkte → Fensterinhalt. Das Fenster liegt auf dem Touch-Bildschirm.
    private func place(_ p: TPoint, _ origin: CGPoint) -> CGPoint {
        guard let w = NSApp.windows.first(where: { $0.title == "Touch testen" }), let s = w.screen, let content = w.contentView else { return CGPoint(x: p.x, y: p.y) }
        let r = w.convertToScreen(content.convert(content.bounds, to: nil))
        return CGPoint(x: p.x - (r.minX - s.frame.minX), y: p.y - (s.frame.maxY - r.maxY))
    }
}
