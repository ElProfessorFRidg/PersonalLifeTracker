import XCTest
@testable import PersonalLifeTracker

final class OpeningMonthTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    /// Le 1er janvier sans taf encore : décembre. Dès la première session, janvier.
    func testAnEmptyMonthGivesWayToTheFinishedOne() {
        let now: Date = makeDate(cal, 2027, 1, 2, 9, 0)
        let december: Date = makeDate(cal, 2026, 12, 28, 10, 0)
        let january: Date = makeDate(cal, 2027, 1, 1, 0, 0)
        XCTAssertEqual(OpeningMonth.start(workStarts: [december], now: now, calendar: cal), makeDate(cal, 2026, 12, 1, 0, 0))
        XCTAssertEqual(OpeningMonth.start(workStarts: [december, makeDate(cal, 2027, 1, 1, 10, 0)], now: now, calendar: cal), january)
        XCTAssertEqual(OpeningMonth.start(workStarts: [], now: now, calendar: cal), january)
        XCTAssertEqual(OpeningMonth.start(workStarts: [makeDate(cal, 2026, 11, 10, 9, 0)], now: now, calendar: cal), january)
    }
}
