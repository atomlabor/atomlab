// TouchController.swift
// Verbindet Monitor, Gestenerkennung und Ausgabe und hält den Zustand für die Oberfläche.

import AppKit
import AnmiteTouchCore
import IOKit.hid
import ServiceManagement

struct AppSettings: Codable, Equatable {
    var gestures = GestureSettings()
    var enabled = true, returnPointer = true, raiseOnTap = true, showHoldRing = true
    var displayUUID: String?

    static let key = "settings.v1"
    static func load() -> AppSettings {
        guard let d = UserDefaults.standard.data(forKey: key), let s = try? JSONDecoder().decode(AppSettings.self, from: d) else { return .init() }
        return s
    }
    func save() { if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Self.key) } }
}

final class TouchController: ObservableObject {
    @Published var settings: AppSettings { didSet { if settings != oldValue { apply(old: oldValue) } } }
    @Published private(set) var hid = HIDSource.State()
    @Published private(set) var display: TouchDisplay?
    @Published private(set) var displays: [TouchDisplay] = []
    @Published private(set) var canListen = false
    @Published private(set) var canPost = false
    /// Nur für das Testfenster: Finger in Bildschirmpunkten, letzte Gesten, Berichte je Sekunde.
    @Published private(set) var fingers: [Contact] = []
    /// Weg des ersten Fingers seit dem Aufsetzen, ebenfalls für das Testfenster.
    @Published private(set) var trail: [TPoint] = []
    @Published private(set) var recent: [String] = []
    @Published private(set) var reportRate = 0
    var wantsDebug = false { didSet { if !wantsDebug { fingers = []; trail = []; recent = [] } } }

    /// Sekunden, die noch aufgezeichnet werden, 0 = keine Aufzeichnung.
    @Published private(set) var recordingLeft = 0

    let pipeline: TouchPipeline
    let injector = Injector()
    private var engine: GestureEngine { pipeline.engine }
    private let source = HIDSource(), probe = SurfaceProbe(), ring = HoldRing()
    private var recording: [String] = [], recordingStart = 0.0
    private var mapper: ScreenMapper?
    private var ticker: DispatchSourceTimer?
    private var reports = 0
    private var timers: [Timer] = []
    private var fixedMapper = false

    init(settings: AppSettings = .load()) {
        self.settings = settings
        pipeline = TouchPipeline(settings: settings.gestures, mapper: ScreenMapper(origin: .zero, size: TSize(width: 1920, height: 1200)))
        pipeline.onLanding = { [weak self] p in if let self { self.probe.begin(at: self.cg(p)) } }
        pipeline.engine.surfaceAt = { [weak self] _ in self?.probe.result().surface ?? .scroll }
        source.onReport = { [weak self] in self?.receive($0) }
        source.onState = { [weak self] s in
            guard let self else { return }
            if !s.connected || !s.exclusive { self.abort() }
            self.hid = s
        }
        injector.returnPointer = settings.returnPointer
        injector.raiseOnTap = settings.raiseOnTap
    }

    // MARK: Lebenslauf

    func start() {
        let nc = NotificationCenter.default, ws = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.updateDisplay() }
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.abort() }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.reopen() }
        }
        updateDisplay()
        updatePermissions(ask: true)
        if settings.enabled { source.start() }
        timers.append(Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.updatePermissions(ask: false) })
        timers.append(Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.wantsDebug, self.reportRate != self.reports { self.reportRate = self.reports }
            self.reports = 0
        })
    }

    func stop() { abort(); source.stop() }
    func reopen() { abort(); if settings.enabled { source.restart() } }

    private func apply(old: AppSettings) {
        settings.save()
        engine.settings = settings.gestures
        injector.returnPointer = settings.returnPointer
        injector.raiseOnTap = settings.raiseOnTap
        if settings.enabled != old.enabled { if settings.enabled { source.start() } else { stop() } }
        if settings.displayUUID != old.displayUUID { updateDisplay() }
    }

    func updateDisplay() {
        guard !fixedMapper else { return }
        abort()
        displays = TouchDisplay.all()
        display = TouchDisplay.find(preferred: settings.displayUUID)
        setMapper(display?.mapper)
    }

    private func setMapper(_ m: ScreenMapper?) {
        mapper = m
        if let m { pipeline.use(m) }
    }

    /// Für den Selbsttest: Berührungen auf einen beliebigen Bildschirm abbilden.
    func useForTesting(_ m: ScreenMapper) { fixedMapper = true; canPost = true; setMapper(m) }

    func updatePermissions(ask: Bool) {
        let listen = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        let post = AXIsProcessTrusted()
        if ask {
            if !listen { IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
            if !post { AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) }
        }
        if listen != canListen { canListen = listen; if listen { reopen() } }
        if post != canPost, !fixedMapper { canPost = post }
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do { if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { NSLog("Anmite Touch: Anmeldeobjekt: \(error.localizedDescription)") }
        }
    }

    // MARK: Datenfluss

    func receive(_ report: [UInt8]) {
        reports += 1
        if recordingLeft > 0 {
            recording.append(String(format: "%.1f ", (now - recordingStart) * 1000) + report.map { String(format: "%02x", $0) }.joined())
        }
        guard mapper != nil, let actions = pipeline.feed(report, at: now) else { return }
        after(actions)
    }

    private func after(_ actions: [TouchAction]) {
        run(actions)
        if wantsDebug, fingers != pipeline.contacts {
            if let p = pipeline.contacts.first?.point { trail = fingers.isEmpty ? [p] : trail.suffix(600) + [p] }
            fingers = pipeline.contacts
        }
        schedule()
    }

    /// Schreibt 20 Sekunden lang mit, was der Monitor sendet, und zeigt die Datei danach im Finder.
    /// Enthalten sind nur Zeitpunkte und Berührungsdaten, nichts vom Bildschirminhalt.
    func record() {
        guard recordingLeft == 0 else { return }
        recording = ["# Anmite Touch \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? "?"), \(ProcessInfo.processInfo.operatingSystemVersionString), mehrere Finger: \(hid.multitouch)"]
        recordingStart = now; recordingLeft = 20
        timers.append(Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            self.recordingLeft -= 1
            guard self.recordingLeft <= 0 else { return }
            t.invalidate(); self.recordingLeft = 0
            let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH-mm-ss"
            let file = folder.appendingPathComponent("Anmite-Aufzeichnung \(f.string(from: Date())).txt")
            do { try self.recording.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8); NSWorkspace.shared.activateFileViewerSelecting([file]) }
            catch { NSAlert(error: error).runModal() }
        })
    }

    private var now: Double { ProcessInfo.processInfo.systemUptime }

    private func schedule() {
        guard pipeline.needsTick else { ticker?.cancel(); ticker = nil; return }
        guard ticker == nil else { return }
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        t.schedule(deadline: .now() + 0.008, repeating: 1.0 / 120, leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            self.after(self.pipeline.tick(at: self.now))
        }
        t.resume(); ticker = t
    }

    private func abort() {
        run(pipeline.cancel())
        ticker?.cancel(); ticker = nil
        ring.hide()
        if !fingers.isEmpty { fingers = [] }
    }

    private func cg(_ p: TPoint) -> CGPoint {
        let g = mapper?.global(p) ?? p
        return CGPoint(x: g.x, y: g.y)
    }

    private func run(_ actions: [TouchAction]) {
        for a in actions {
            if wantsDebug { note(a) }
            guard canPost else { continue }
            switch a {
            case .tap(let p, let n): injector.tap(cg(p), count: n)
            case .secondaryTap(let p): injector.secondaryTap(cg(p))
            case .dragBegan(let p, let n): injector.dragBegan(probe.result().snap ?? cg(p), clickCount: n)
            case .dragMoved(let p): injector.dragMoved(cg(p))
            case .dragEnded(let p): injector.dragEnded(cg(p))
            case .scroll(let f, let p, let dx, let dy): injector.scroll(f, momentum: false, at: cg(p), dx: dx, dy: dy)
            case .momentum(let f, let p, let dx, let dy): injector.scroll(f, momentum: true, at: cg(p), dx: dx, dy: dy)
            case .zoom(let f, let p, let d): injector.zoom(f, at: cg(p), delta: d)
            case .system(let s): injector.perform(s, at: cg(TPoint(x: engine.screen.width / 2, y: engine.screen.height / 2)))
            case .holdBegan(let p): if settings.showHoldRing { ring.show(at: cg(p)) }
            case .holdEnded: ring.hide()
            }
        }
    }

    private func note(_ a: TouchAction) {
        let text: String
        switch a {
        case .tap(_, let n): text = n == 1 ? "Tippen" : n == 2 ? "Doppeltippen" : "Dreifachtippen"
        case .secondaryTap: text = "Kontextmenü"
        case .dragBegan: text = "Ziehen"
        case .scroll(.began, _, _, _): text = "Scrollen"
        case .momentum(.began, _, _, _): text = "Nachlauf"
        case .zoom(.began, _, _): text = "Zoomen"
        case .system(let s): text = s.title
        default: return
        }
        recent = Array(([text] + recent).prefix(6))
    }
}

extension SystemAction {
    var title: String {
        switch self {
        case .none: return "Nichts"
        case .missionControl: return "Mission Control"
        case .appExpose: return "App Exposé"
        case .spaceLeft: return "Vorheriger Space"
        case .spaceRight: return "Nächster Space"
        case .notificationCenter: return "Mitteilungszentrale"
        case .controlCenter: return "Kontrollzentrum"
        case .showDesktop: return "Schreibtisch zeigen"
        case .apps: return "Apps"
        case .spotlight: return "Spotlight"
        case .back: return "Zurück"
        case .forward: return "Vorwärts"
        }
    }
}
