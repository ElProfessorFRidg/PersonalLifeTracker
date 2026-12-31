import XCTest
@testable import PersonalLifeTracker

final class HourglassTests: XCTestCase {
    func testTheGlassIsNarrowAtTheNeckAndWideInTheBulb() {
        XCTAssertEqual(Hourglass.half(0), Hourglass.neck, accuracy: 0.0001)
        XCTAssertEqual(Hourglass.half(0.7), 0.5, accuracy: 0.0001)
        XCTAssertLessThan(Hourglass.half(1), 0.5)
        XCTAssertTrue(Hourglass.outline.allSatisfy { abs($0.x) <= 0.5 && abs($0.y) <= Hourglass.bulb })
    }

    func testSandMovesFromTopToBottom() {
        var top: Double = 2
        var bottom: Double = 2
        for step in 0...20 {
            let left: Double = 1 - Double(step) / 20
            XCTAssertLessThan(Hourglass.topLevel(left: left), top)
            XCTAssertLessThan(Hourglass.bottomLevel(left: left), bottom)
            top = Hourglass.topLevel(left: left)
            bottom = Hourglass.bottomLevel(left: left)
        }
        XCTAssertEqual(top, 0, accuracy: 0.0001)
        XCTAssertEqual(Hourglass.bottomLevel(left: 1), 1, accuracy: 0.0001)
        XCTAssertTrue(Hourglass.bottom(left: 1).isEmpty)
        XCTAssertTrue(Hourglass.top(left: 0).isEmpty)
    }

    func testSandStaysInsideTheGlass() {
        for step in 0...50 {
            let left: Double = Double(step) / 50
            for spot in Hourglass.top(left: left) + Hourglass.bottom(left: left) {
                XCTAssertLessThanOrEqual(abs(spot.y), Hourglass.bulb + 0.0001)
                XCTAssertLessThanOrEqual(abs(spot.x), Hourglass.half(abs(spot.y) / Hourglass.bulb) + 0.035, "reste \(left), y \(spot.y)")
            }
        }
    }

    func testShareLeftIsBounded() {
        let start: Date = Date(timeIntervalSinceReferenceDate: 0)
        let end: Date = Date(timeIntervalSinceReferenceDate: 100)
        XCTAssertEqual(Hourglass.left(start: start, end: end, now: Date(timeIntervalSinceReferenceDate: 25)), 0.75)
        XCTAssertEqual(Hourglass.left(start: start, end: end, now: Date(timeIntervalSinceReferenceDate: 300)), 0)
        XCTAssertEqual(Hourglass.left(start: start, end: end, now: Date(timeIntervalSinceReferenceDate: -5)), 1)
        XCTAssertEqual(Hourglass.left(start: end, end: end, now: start), 0)
    }
}
