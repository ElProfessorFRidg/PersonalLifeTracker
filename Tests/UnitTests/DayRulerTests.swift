import XCTest
@testable import PersonalLifeTracker

/// La règle d'une journée. 2026-11-16 est un lundi.
final class DayRulerTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func at(_ h: Int, _ m: Int = 0) -> Date { return makeDate(cal, 2026, 11, 16, h, m) }

    private func span(_ from: Date, _ to: Date) -> DateInterval { return DateInterval(start: from, end: to) }

    private func ruler(_ block: DateInterval, _ others: [DateInterval] = []) -> DayRuler {
        return DayRuler(day: at(0), block: block, others: others, calendar: cal)
    }

    func testTheLineShowsTheWholeDayAndWhatStandsOut() {
        XCTAssertEqual(ruler(span(at(9), at(12))).axis, span(at(7), at(22)))
        XCTAssertEqual(ruler(span(at(5), at(12))).axis.start, at(4, 30))
        XCTAssertEqual(ruler(span(at(21), at(24))).axis.end, at(24, 30))
        XCTAssertEqual(ruler(span(at(0), at(1))).axis.start, at(0))
        XCTAssertEqual(ruler(span(at(9), at(12)), [span(at(20), at(23))]).axis.end, at(23, 30))
        XCTAssertEqual(ruler(span(at(9), at(12))).hours(calendar: cal), [at(8), at(12), at(16), at(20)])
    }

    /// Quinze heures sur 300 points : 20 points par heure.
    private func drag(_ grip: DayRuler.Grip, _ distance: Double, block: DateInterval? = nil, marks: [Date] = [], latest: Date? = nil) -> DateInterval {
        let from: DateInterval = block ?? span(at(9), at(12))
        return ruler(from).moved(grip, from: from, distance: distance, width: 300, marks: marks, latest: latest)
    }

    func testEachEndStretchesByFiveMinutes() {
        XCTAssertEqual(drag(.start, 20), span(at(10), at(12)))
        XCTAssertEqual(drag(.start, 1), span(at(9, 5), at(12)))
        XCTAssertEqual(drag(.end, -20), span(at(9), at(11)))
        XCTAssertEqual(drag(.whole, 40), span(at(11), at(14)))
        XCTAssertEqual(drag(.end, 20).start, at(9))
    }

    func testABlockNeverFlipsNorLeavesTheLine() {
        XCTAssertEqual(drag(.start, 200), span(at(11, 45), at(12)))
        XCTAssertEqual(drag(.end, -200), span(at(9), at(9, 15)))
        XCTAssertEqual(drag(.start, -200), span(at(7), at(12)))
        XCTAssertEqual(drag(.whole, 900), span(at(19), at(22)))
        XCTAssertEqual(drag(.whole, -900), span(at(7), at(10)))
        XCTAssertEqual(drag(.end, 200, latest: at(13)), span(at(9), at(13)))
        XCTAssertEqual(drag(.whole, 200, latest: at(13)), span(at(10), at(13)))
    }

    func testANeighbourAttracts() {
        // 40 points : 14 h. Le voisin commence à 14 h 07.
        XCTAssertEqual(drag(.end, 40, marks: [at(14, 7)]).end, at(14, 7))
        XCTAssertEqual(drag(.end, 40, marks: [at(14, 20)]).end, at(14))
        // Le bloc se cale juste avant ce qui suit, sans changer de durée.
        XCTAssertEqual(drag(.whole, 40, marks: [at(14, 7)]), span(at(11, 7), at(14, 7)))
    }
}
