import XCTest
@testable import PersonalLifeTracker

final class WeekShareRulesTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc
    private let shop: UUID = UUID()

    private var shifts: [ShiftFact] {
        return [ShiftFact(start: nov16(18, 0), end: nov16(22, 0), placeID: shop),
                ShiftFact(start: nov16(8, 0), end: nov16(17, 0), activity: .education)]
    }

    func testSevenDaysWithTheirHoursInOrder() {
        let days: [WeekShareDay] = WeekShareRules.days(shifts, weekStart: nov16(0, 0), calendar: calendar)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.first?.spans, ["08:00 à 17:00", "18:00 à 22:00"])
        XCTAssertEqual(days.first?.activities, [.education, .work])
        XCTAssertEqual(days.last?.spans, [])
        XCTAssertEqual(WeekShareRules.workMinutes(shifts), 240)
    }

    func testCalendarFileIsReadBackByTheAppItself() {
        let text: String = WeekShareRules.ics(shifts, placeName: { $0 == nil ? nil : "Supérette, centre" }, now: nov16(7, 0))
        XCTAssertTrue(text.contains("DTSTART:20261116T180000Z\r\nDTEND:20261116T220000Z\r\nSUMMARY:Taf\r\nLOCATION:Supérette\\, centre"))
        XCTAssertEqual(text.components(separatedBy: "BEGIN:VEVENT").count - 1, 2)
        let back: ICSReader.Result = ICSReader.read(text, calendar: calendar, now: nov16(7, 0))
        XCTAssertEqual(back.items.map { $0.start }.sorted(), [nov16(8, 0), nov16(18, 0)])
        XCTAssertTrue(text.hasSuffix("END:VCALENDAR\r\n"))
    }
}
