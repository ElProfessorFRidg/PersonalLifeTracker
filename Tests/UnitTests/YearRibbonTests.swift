import XCTest
@testable import PersonalLifeTracker

final class YearRibbonTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func span(_ start: Date, _ end: Date) -> BreakSpan {
        return BreakSpan(item: SchoolBreak(id: "x", name: "Vacances", zone: "all", startDay: "", endDay: ""), start: start, end: end)
    }

    func testBreaksStayInsideTheYear() {
        let christmas: BreakSpan = span(makeDate(cal, 2026, 12, 19, 0, 0), makeDate(cal, 2027, 1, 3, 0, 0))
        let this: YearRibbon = YearRibbon.make(year: 2026, breaks: [christmas], holidays: [], now: makeDate(cal, 2026, 1, 1, 0, 0), calendar: cal)
        XCTAssertEqual(this.breaks.first?.lowerBound ?? 0, (11 + 18.0 / 31) / 12, accuracy: 0.0001)
        XCTAssertEqual(this.breaks.first?.upperBound, 1)
        let next: YearRibbon = YearRibbon.make(year: 2027, breaks: [christmas], holidays: [], now: makeDate(cal, 2026, 12, 25, 0, 0), calendar: cal)
        XCTAssertEqual(next.breaks.first?.lowerBound, 0)
        XCTAssertEqual(next.breaks.first?.upperBound ?? 0, 3.0 / 31 / 12, accuracy: 0.0001)
        XCTAssertNil(next.today)
        XCTAssertTrue(YearRibbon.make(year: 2030, breaks: [christmas], holidays: [], now: makeDate(cal, 2026, 1, 1, 0, 0), calendar: cal).breaks.isEmpty)
    }

    func testTodayAndHolidaysSitInTheirMonth() {
        let ribbon: YearRibbon = YearRibbon.make(year: 2026, breaks: [], holidays: [makeDate(cal, 2026, 7, 14, 0, 0)], now: makeDate(cal, 2026, 12, 31, 12, 0), calendar: cal)
        XCTAssertEqual(Int((ribbon.holidays.first ?? 0) * 12), 6)
        XCTAssertEqual(ribbon.today ?? 0, (11 + 30.5 / 31) / 12, accuracy: 0.0001)
    }
}
