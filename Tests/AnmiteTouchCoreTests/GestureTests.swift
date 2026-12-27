import XCTest
@testable import AnmiteTouchCore

/// Spielt Fingerbewegungen so ab, wie der Monitor sie meldet: 100 Berichte je Sekunde, Takt alle 8 ms.
final class Finger {
    let e: GestureEngine
    var t = 0.0, out: [TouchAction] = []
    let ppm = 1920.0 / 301.0
    init(_ s: GestureSettings = .init()) {
        e = GestureEngine(settings: s, screen: TSize(width: 1920, height: 1200), pointsPerMM: 1920.0 / 301.0)
    }
    func wait(_ s: Double) { let end = t + s; while t < end { t += 0.008; out += e.tick(at: t) } }
    func down(_ x: Double, _ y: Double) { set([TPoint(x: x, y: y)]) }
    func set(_ p: [TPoint]) { out += e.update(p.enumerated().map { Contact(id: $0.offset, point: $0.element, down: true) }, at: t) }
    func up() { set([]) }
    func move(_ a: [TPoint], _ b: [TPoint], time: Double) {
        let n = Int(time / 0.01)
        for i in 1...n {
            t += 0.01; let k = Double(i) / Double(n)
            set(zip(a, b).map { TPoint(x: $0.x + ($1.x - $0.x) * k, y: $0.y + ($1.y - $0.y) * k) })
            out += e.tick(at: t)
        }
    }
    func swipe(_ a: TPoint, _ b: TPoint, time: Double) { set([a]); move([a], [b], time: time); up() }
    func tap(_ x: Double, _ y: Double) { down(x, y); wait(0.06); up() }
}
func P(_ x: Double, _ y: Double) -> TPoint { TPoint(x: x, y: y) }

final class GestureTests: XCTestCase {
    func testTapDoubleTapTriple() {
        let f = Finger()
        f.tap(500, 500); f.wait(0.1); f.tap(504, 498); f.wait(0.1); f.tap(500, 500)
        XCTAssertEqual(f.out, [.tap(P(500, 500), count: 1), .tap(P(504, 498), count: 2), .tap(P(500, 500), count: 3)])
    }
    func testTwoSlowTapsStaySingle() {
        let f = Finger(); f.tap(500, 500); f.wait(0.6); f.tap(500, 500)
        XCTAssertEqual(f.out, [.tap(P(500, 500), count: 1), .tap(P(500, 500), count: 1)])
    }
    func testTremblingFingerStillTaps() {
        let f = Finger(); f.down(500, 500); f.t += 0.01; f.down(505, 503); f.t += 0.01; f.down(498, 499); f.up()
        XCTAssertEqual(f.out, [.tap(P(500, 500), count: 1)])
    }
    func testHoldAndLiftIsRightClick() {
        let f = Finger(); f.down(500, 500); f.wait(0.55); f.up()
        XCTAssertEqual(f.out, [.holdBegan(P(500, 500)), .holdEnded, .secondaryTap(P(500, 500))])
    }
    func testLongHoldOpensMenuWithoutLifting() {
        let f = Finger(); f.down(500, 500); f.wait(1.2)
        XCTAssertEqual(f.out.last, .secondaryTap(P(500, 500)))
        let n = f.out.count; f.move([P(500, 500)], [P(600, 600)], time: 0.2); f.up()
        XCTAssertEqual(f.out.count, n)
    }
    func testScrollFollowsFingerAndCoasts() {
        let f = Finger(); f.swipe(P(900, 800), P(900, 400), time: 0.25); f.wait(4)
        let s = f.out.reduce(0.0) { if case .scroll(_, _, _, let dy) = $1 { return $0 + dy }; return $0 }
        let m = f.out.reduce(0.0) { if case .momentum(_, _, _, let dy) = $1 { return $0 + dy }; return $0 }
        XCTAssertEqual(s, -385, accuracy: 30); XCTAssertLessThan(m, -400); XCTAssertGreaterThan(m, -1100)
        guard case .scroll(.began, _, _, _) = f.out.first, case .momentum(.ended, _, _, _) = f.out.last else { return XCTFail() }
        XCTAssertFalse(f.e.needsTick)
    }
    func testRestBeforeLiftDoesNotCoast() {
        let f = Finger(); f.down(900, 800); f.move([P(900, 800)], [P(900, 400)], time: 0.3); f.wait(0.2); f.up(); f.wait(1)
        XCTAssertFalse(f.out.contains { if case .momentum = $0 { return true }; return false })
    }
    func testTouchStopsCoastingWithoutClicking() {
        let f = Finger(); f.swipe(P(900, 800), P(900, 400), time: 0.2); f.wait(0.2); f.tap(900, 600); f.wait(1)
        guard case .momentum(.ended, _, _, _) = f.out.last else { return XCTFail("\(f.out.suffix(2))") }
        XCTAssertFalse(f.out.contains { if case .tap = $0 { return true }; return false })
    }
    func testHoldThenMoveDragsFromStart() {
        let f = Finger(); f.down(500, 500); f.wait(0.5); f.move([P(500, 500)], [P(700, 500)], time: 0.3); f.up(); f.wait(0.1)
        XCTAssertEqual(f.out[2], .dragBegan(P(500, 500), clickCount: 1))
        guard case .dragEnded(let p) = f.out.last else { return XCTFail() }
        XCTAssertEqual(p.x, 700, accuracy: 12)
    }
    func testSliderDragsAtOnce() {
        let f = Finger(); f.e.surfaceAt = { _ in .drag }
        f.swipe(P(500, 500), P(700, 500), time: 0.3); f.wait(0.1)
        XCTAssertEqual(f.out.first, .dragBegan(P(500, 500), clickCount: 1))
    }
    func testShortDropoutKeepsDragAlive() {
        let f = Finger(); f.e.surfaceAt = { _ in .drag }
        f.down(500, 500); f.move([P(500, 500)], [P(600, 500)], time: 0.2)
        f.up(); f.t += 0.012; f.out += f.e.tick(at: f.t); f.move([P(600, 500)], [P(700, 500)], time: 0.2); f.up(); f.wait(0.1)
        XCTAssertEqual(f.out.filter { if case .dragEnded = $0 { return true }; return false }.count, 1)
    }
    func testDoubleTapSlideZooms() {
        let f = Finger(); f.tap(900, 500); f.wait(0.1); f.down(900, 500); f.move([P(900, 500)], [P(900, 800)], time: 0.4); f.up(); f.wait(0.1)
        let z = f.out.reduce(0.0) { if case .zoom(_, _, let d) = $1 { return $0 + d }; return $0 }
        XCTAssertEqual(z, 0.65, accuracy: 0.12); XCTAssertEqual(f.out.last, .zoom(.ended, at: P(900, 500), delta: 0))
    }
    func testDoubleTapSlideCanSelect() {
        var s = GestureSettings(); s.doubleTapSlide = .select
        let f = Finger(s); f.tap(900, 500); f.wait(0.1); f.swipe(P(900, 500), P(1100, 500), time: 0.3)
        XCTAssertTrue(f.out.contains(.dragBegan(P(900, 500), clickCount: 2)))
    }
    func testEdges() {
        func run(_ a: TPoint, _ b: TPoint) -> [TouchAction] { let f = Finger(); f.swipe(a, b, time: 0.25); f.wait(1); return f.out }
        XCTAssertEqual(run(P(900, 1195), P(900, 900)), [.system(.missionControl)])
        XCTAssertEqual(run(P(1200, 1195), P(800, 1190)), [.system(.spaceRight)])
        XCTAssertEqual(run(P(800, 1195), P(1200, 1190)), [.system(.spaceLeft)])
        XCTAssertEqual(run(P(1915, 600), P(1500, 600)), [.system(.notificationCenter)])
        XCTAssertEqual(run(P(1900, 5), P(1890, 300)), [.system(.controlCenter)])
        XCTAssertEqual(run(P(4, 600), P(300, 610)), [.system(.back)])
    }
    func testScrollBarAtRightEdgeStillWorks() {
        let f = Finger(); f.e.surfaceAt = { _ in .drag }
        f.swipe(P(1915, 300), P(1915, 700), time: 0.3); f.wait(0.1)
        XCTAssertEqual(f.out.first, .dragBegan(P(1915, 300), clickCount: 1))
    }
    func testAbortedEdgeSwipeDoesNothing() {
        let f = Finger(); f.swipe(P(1915, 600), P(1885, 600), time: 0.2); f.wait(0.5); XCTAssertEqual(f.out, [])
    }
    func testSecondFingerJumpDoesNotRipContent() {
        let f = Finger(); f.down(900, 600); f.move([P(900, 600)], [P(900, 560)], time: 0.2)
        for _ in 0..<4 { f.t += 0.005; f.down(1500, 200); f.t += 0.005; f.down(900, 560) }
        f.up(); f.wait(0.5)
        for a in f.out { if case .scroll(_, _, let dx, let dy) = a { XCTAssertLessThan(abs(dx) + abs(dy), 40) } }
    }
    func testCancelReleasesButton() {
        let f = Finger(); f.e.surfaceAt = { _ in .drag }
        f.down(500, 500); f.move([P(500, 500)], [P(600, 500)], time: 0.2)
        guard case .dragEnded = f.e.cancel().last else { return XCTFail() }
        XCTAssertFalse(f.e.needsTick)
    }
    func testTwoFingers() {
        let tap = Finger(); tap.set([P(500, 500), P(620, 500)]); tap.wait(0.08); tap.up()
        XCTAssertEqual(tap.out, [.secondaryTap(P(560, 500))])
        let pinch = Finger(); let a = [P(800, 600), P(900, 600)]
        pinch.set(a); pinch.move(a, [P(650, 600), P(1050, 600)], time: 0.3); pinch.up()
        let z = pinch.out.reduce(0.0) { if case .zoom(_, _, let d) = $1 { return $0 + d }; return $0 }
        XCTAssertGreaterThan(z, 0.8)
        let sc = Finger(); sc.set(a); sc.move(a, a.map { P($0.x, $0.y - 300) }, time: 0.3); sc.up(); sc.wait(0.05)
        XCTAssertTrue(sc.out.contains { if case .momentum = $0 { return true }; return false })
    }
    func testThreeFingersUpOpensMissionControlOnce() {
        let a = [P(600, 900), P(760, 880), P(920, 900)], f = Finger()
        f.set(a); f.move(a, a.map { P($0.x, $0.y - 300) }, time: 0.3); f.set([a[0]]); f.up()
        XCTAssertEqual(f.out, [.system(.missionControl)])
    }
    func testOldSettingsStillLoad() throws {
        let s = try JSONDecoder().decode(GestureSettings.self, from: Data(#"{"scrollSpeed":2,"edgeLeft":"gibtsNicht"}"#.utf8))
        XCTAssertEqual(s.scrollSpeed, 2); XCTAssertEqual(s.edgeLeft, .back); XCTAssertTrue(s.momentum)
        XCTAssertEqual(try JSONDecoder().decode(GestureSettings.self, from: JSONEncoder().encode(s)), s)
    }
}

final class ReportTests: XCTestCase {
    let p = AnmiteReportParser()
    func testMouseReport() {
        let f = p.parse([7, 1, 0xFF, 0x3F, 0x7F, 0x25, 0])!
        XCTAssertEqual(f.contacts, [Contact(id: 0, point: TPoint(x: 1, y: 1), down: true)])
        XCTAssertEqual(p.parse([7, 0, 0xFF, 0x3F, 0x7F, 0x25, 0])!.contacts, [])
        XCTAssertNil(p.parse([7, 1, 0])); XCTAssertNil(p.parse([])); XCTAssertNil(p.parse([0x50, 1, 2, 3, 4, 5, 6]))
    }
    func testDigitizerReport() {
        var r: [UInt8] = [13, 0x01, 0, 0, 0, 0, 0x31, 0x00, 0x20, 0xC0, 0x12]
        r += [UInt8](repeating: 0, count: 40) + [0, 0, 2]
        let f = p.parse(r)!
        XCTAssertEqual(f.contacts.map(\.id), [0, 3])
        XCTAssertEqual(f.contacts[1].point.x, 0.5, accuracy: 0.001); XCTAssertEqual(f.contacts[1].point.y, 0.5, accuracy: 0.001)
    }
    func testRotation() {
        func m(_ r: Int, _ w: Double, _ h: Double) -> TPoint {
            ScreenMapper(origin: .zero, size: TSize(width: w, height: h), rotation: r).local(TPoint(x: 0.25, y: 0.1))
        }
        XCTAssertEqual(m(0, 1920, 1200), P(480, 120)); XCTAssertEqual(m(180, 1920, 1200), P(1440, 1080))
        XCTAssertEqual(m(90, 1200, 1920), P(1080, 480)); XCTAssertEqual(m(270, 1200, 1920), P(120, 1440))
        XCTAssertEqual(ScreenMapper(origin: P(1512, -50), size: TSize(width: 1920, height: 1200)).global(P(10, 10)), P(1522, -40))
    }
}
