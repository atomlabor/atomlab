import XCTest
@testable import AnmiteTouchCore

/// Echte Aufzeichnungen des Touch-Chips. Die Sollwerte stammen aus dem Projekt, das sie aufgenommen hat.
final class RecordingTests: XCTestCase {
    struct Tally: Equatable { var scroll = 0, tap = 0, right = 0, drag = 0, other = 0 }

    static func play(_ name: String, clean: Bool = true, log: Bool = false) throws -> Tally {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Recordings/\(name)", withExtension: "txt"))
        let map = ScreenMapper(origin: .zero, size: TSize(width: 1920, height: 1280), panelMM: TSize(width: 221.9, height: 147.9))
        var set = GestureSettings()                       // Randgesten aus, sonst zählen Wischer am Rand anders
        set.edgeBottomUp = .none; set.edgeBottomLeft = .none; set.edgeBottomRight = .none
        set.edgeLeft = .none; set.edgeRight = .none; set.edgeTop = .none; set.cornerTopRight = .none
        set.doubleTapSlide = .off
        set.momentum = false                              // sonst hält der nächste Tipper nur den Nachlauf an
        let p = TouchPipeline(settings: set, mapper: map); p.cleansSingleTouch = clean
        var n = Tally(), now = 0.0
        func count(_ a: [TouchAction], _ t: Double) {
            for x in a {
                var name = ""
                switch x {
                case .scroll(.began, let q, _, _): n.scroll += 1; name = "scroll \(Int(q.x / 8.65)),\(Int(q.y / 8.65))"
                case .tap(let q, let c): n.tap += 1; name = "tap\(c) \(Int(q.x / 8.65)),\(Int(q.y / 8.65))"
                case .secondaryTap: n.right += 1; name = "rechts"
                case .dragBegan: n.drag += 1; name = "zug"
                case .zoom(.began, _, _), .system: n.other += 1; name = "\(x)"
                default: continue
                }
                if log { print(String(format: "   %.3f %@", t, name)) }
            }
        }
        for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
            let f = line.split(separator: " "), t = Double(f[0])! / 1000 + 1, h = Array(f[1])
            while now + 0.008 < t { now = max(now + 0.008, t - 3); count(p.tick(at: now), now) }
            now = t
            count(p.feed(stride(from: 0, to: h.count, by: 2).map { UInt8(String(h[$0...$0 + 1]), radix: 16)! }, at: t) ?? [], t)
        }
        for _ in 0..<500 { now += 0.008; count(p.tick(at: now), now) }
        return n
    }

    static let wanted: [(String, Tally)] = [
        ("nudges-2026-11-26", Tally(scroll: 6, tap: 1)), ("short-nudge-2026-11-26", Tally(scroll: 3, tap: 6)),
        ("storm-2026-11-26", Tally(scroll: 15, tap: 8, drag: 1)), ("garbled-drags-2026-11-27", Tally(scroll: 7, tap: 10)),
        ("drag-2026-11-27", Tally(scroll: 13, tap: 4)),
    ]

    static func off(_ r: Tally, _ w: Tally) -> Int {
        abs(r.scroll - w.scroll) + abs(r.tap - w.tap) + abs(r.right - w.right) + abs(r.drag - w.drag) + r.other
    }

    /// Ohne Bereinigung liegt die Erkennung bei den fünf ausgezählten Aufzeichnungen 46-mal daneben.
    func testCleaningRemovesPhantoms() throws {
        var raw = 0, clean = 0
        for (n, w) in Self.wanted {
            let a = try Self.play(n, clean: false), b = try Self.play(n)
            print("\(n)\n  soll \(w)\n  roh \(a)\n  sauber \(b)")
            raw += Self.off(a, w); clean += Self.off(b, w)
            XCTAssertLessThanOrEqual(Self.off(b, w), Self.off(a, w), n)
        }
        print("Fehler roh \(raw), sauber \(clean)")
        XCTAssertGreaterThan(raw, 40); XCTAssertLessThanOrEqual(clean, 10)
    }
    func testLongPressStaysOneRightClick() throws {
        XCTAssertEqual(try Self.play("long-press-2026-11-26").right, 1)
    }
}

final class TrackerTests: XCTestCase {
    /// Die App braucht Vorlauf, um einen Regler zu erkennen, bevor der Finger ihn zieht.
    func testLandingIsAnnouncedWithFirstReportAndOnlyOnce() {
        let p = TouchPipeline(mapper: ScreenMapper(origin: .zero, size: TSize(width: 1920, height: 1200))); var n = 0
        p.onLanding = { _ in n += 1 }
        for i in 0..<5 { _ = p.feed([7, 1, 0, 0x20, 0, 0x10, 0], at: 1 + Double(i) * 0.017); XCTAssertEqual(n, 1) }
        for i in 5..<20 { _ = p.feed([7, 0, 0, 0x20, 0, 0x10, 0], at: 1 + Double(i) * 0.017); _ = p.tick(at: 1 + Double(i) * 0.017) }
        _ = p.feed([7, 1, 0, 0x20, 0, 0x10, 0], at: 3); XCTAssertEqual(n, 2)
    }
    func run(_ f: [(Double, TPoint?)]) -> [SingleTouchTracker.Output] {
        var k = SingleTouchTracker(), out: [SingleTouchTracker.Output] = [], now = 0.0
        for (t, p) in f { while now + 0.008 < t { now += 0.008; out += k.tick(at: now) }; now = t; out += k.feed(p, at: t) }
        for _ in 0..<60 { now += 0.008; out += k.tick(at: now) }
        return out
    }
    func testFalseLiftDoesNotEndTouch() {
        let o = run([(1, P(50, 50)), (1.017, P(50, 50)), (1.034, P(50, 50)), (1.051, nil), (1.068, P(51, 50)), (1.085, P(51, 50)), (1.102, nil)])
        XCTAssertEqual(o.filter { if case .lift = $0 { return true }; return false }, [.lift(at: 1.102)])
    }
    func testJumpIsDropped() {
        let o = run([(1, P(50, 50)), (1.017, P(50, 50)), (1.034, P(50, 50)), (1.051, P(180, 52)), (1.068, P(50, 51)), (1.085, nil)])
        XCTAssertFalse(o.contains { if case .touch(let p, _) = $0 { return p.x > 60 }; return false })
    }
    func testFastFlickPasses() {
        let o = run([(1, P(100, 150)), (1.017, P(100, 149)), (1.034, P(100, 146)), (1.051, P(101, 128)), (1.068, P(101, 104)), (1.085, P(102, 78)), (1.1, nil)])
        XCTAssertEqual(o.count, 7)
    }
    func testOriginIsNoTouch() { XCTAssertEqual(run([(1, P(0, 0)), (1.017, P(0, 0)), (1.034, P(0, 0)), (1.05, nil)]), []) }
    func testSingleReportStillCounts() {
        XCTAssertEqual(run([(1, P(50, 50)), (1.05, nil)]), [.touch(P(50, 50), at: 1), .lift(at: 1.05)])
        XCTAssertEqual(run([(1, P(50, 50)), (1.6, nil)]), [.touch(P(50, 50), at: 1), .lift(at: 1.6)])
        XCTAssertEqual(run([(1, P(50, 50)), (1.017, nil)]), [])
    }
}
