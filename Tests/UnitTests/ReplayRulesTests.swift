import XCTest
@testable import PersonalLifeTracker

final class ReplayRulesTests: XCTestCase {

    private func day(_ sessions: [(start: Date, end: Date?)], now: Date) -> Date {
        return TestCalendar.utc.startOfDay(for: ReplayRules.openingDay(sessions: sessions, now: now, calendar: TestCalendar.utc))
    }

    func testOpensTodayWhenSomethingHappenedToday() {
        XCTAssertEqual(day([(nov16(9, 0), nov16(12, 0)), (nov17(8, 0), nov17(9, 0))], now: nov17(20, 0)), nov17(0, 0))
        // Session de nuit commencée la veille, encore en cours ou finie ce matin.
        XCTAssertEqual(day([(nov16(22, 0), nil)], now: nov17(1, 0)), nov17(0, 0))
        XCTAssertEqual(day([(nov16(22, 0), nov17(6, 0))], now: nov17(10, 0)), nov17(0, 0))
    }

    func testOpensTheLastDayWithASessionOtherwise() {
        // 0 h 08 : la journée qui vient de finir, pas celle qui commence.
        XCTAssertEqual(day([(nov16(9, 0), nov16(12, 0)), (nov16(17, 0), nov16(21, 0))], now: nov17(0, 8)), nov16(0, 0))
        XCTAssertEqual(day([], now: nov17(10, 0)), nov17(0, 0))
        XCTAssertEqual(day([(nov17(18, 0), nov17(21, 0))], now: nov17(10, 0)), nov17(0, 0))
    }

    func testNextGoesBackToTheFirstEventAtTheEnd() {
        XCTAssertEqual(ReplayRules.next(after: 24, events: [17, 21], lastHour: 24), 17)
        XCTAssertEqual(ReplayRules.next(after: 17, events: [17, 21], lastHour: 24), 21)
        XCTAssertEqual(ReplayRules.next(after: 21, events: [17, 21], lastHour: 24), 24)
        // Journée en cours, 14 h 30 : la fin est maintenant.
        XCTAssertEqual(ReplayRules.next(after: 14.5, events: [9], lastHour: 14.5), 9)
        XCTAssertEqual(ReplayRules.next(after: 24, events: [], lastHour: 24), 24)
    }
}
