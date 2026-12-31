import XCTest
@testable import PersonalLifeTracker

final class SessionTraceTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func at(_ hour: Int, _ minute: Int = 0) -> Date { return makeDate(cal, 2026, 12, 23, hour, minute) }

    private func trace(_ start: Date, _ end: Date, pauses: [BreakInterval] = [], shifts: [ShiftFact]? = nil) -> SessionTrace? {
        return SessionTrace.make(start: start, end: end, activity: .work, pauses: pauses, shifts: shifts ?? [ShiftFact(start: at(18), end: at(21))])
    }

    func testEarlyInAndLateOut() throws {
        let found: SessionTrace = try XCTUnwrap(trace(at(17, 30), at(21, 30)))
        XCTAssertEqual(found.startText, "30 min en avance")
        XCTAssertEqual(found.endText, "30 min de plus")
        XCTAssertEqual(found.done, 0...1)
        XCTAssertEqual(found.planned.lowerBound, 0.125, accuracy: 0.0001)
        XCTAssertEqual(found.planned.upperBound, 0.875, accuracy: 0.0001)
    }

    func testLateInEarlyOutAndOnTime() {
        XCTAssertEqual(trace(at(18, 10), at(20, 45))?.startText, "10 min de retard")
        XCTAssertEqual(trace(at(18, 10), at(20, 45))?.endText, "15 min avant la fin")
        XCTAssertEqual(trace(at(18).addingTimeInterval(40), at(21).addingTimeInterval(20))?.startText, "Pile à l'heure")
        XCTAssertEqual(trace(at(18).addingTimeInterval(40), at(21).addingTimeInterval(20))?.endText, "Pile à l'heure")
    }

    func testOnlyTheSlotItReallyMatches() {
        XCTAssertNil(trace(at(8), at(10)))
        XCTAssertNil(trace(at(18), at(18)))
        XCTAssertNil(trace(at(18), at(21), shifts: [ShiftFact(start: at(18), end: at(21), activity: .education)]))
        let two: [ShiftFact] = [ShiftFact(start: at(14), end: at(18)), ShiftFact(start: at(18), end: at(21))]
        XCTAssertEqual(trace(at(17, 55), at(21), shifts: two)?.startText, "5 min en avance")
    }

    func testBreaksStayInsideTheSession() {
        let found: SessionTrace? = trace(at(18), at(20), pauses: [BreakInterval(start: at(19), end: at(19, 30)), BreakInterval(start: at(20, 30), end: nil)])
        XCTAssertEqual(found?.pauses.count, 1)
        XCTAssertEqual(found?.pauses.first?.lowerBound ?? 0, 1.0 / 3, accuracy: 0.0001)
    }
}
