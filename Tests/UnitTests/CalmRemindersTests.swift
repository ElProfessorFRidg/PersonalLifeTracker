import XCTest
@testable import PersonalLifeTracker

final class CalmRemindersTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func item(_ type: String, _ day: Int, _ hour: Int, _ minute: Int = 0) -> CalmReminders.Item {
        return CalmReminders.Item(id: "\(type).\(day).\(hour).\(minute)", type: type, date: makeDate(cal, 2026, 11, day, hour, minute))
    }

    /// Dimanche à 18 h : un seul sonne.
    func testOnlyOneRingsAtTheSameTime() {
        let hushed: [String] = CalmReminders.toHush([item("weekend_preview", 29, 18), item("recaps", 29, 18), item("homework", 29, 18, 20), item("big_day", 29, 19)], calendar: cal)
        XCTAssertEqual(Set(hushed), ["weekend_preview.29.18.0", "homework.29.18.20"])
    }

    func testAnUrgentReminderAlwaysRingsAndQuietsTheOthers() {
        let hushed: [String] = CalmReminders.toHush([item("homework", 17, 17), item("travel_departure", 17, 17), item("travel_departure", 17, 17, 5)], calendar: cal)
        XCTAssertEqual(hushed, ["homework.17.17.0"])
    }

    func testTwoCalmRingsADay() {
        let hushed: [String] = CalmReminders.toHush([item("homework", 17, 10), item("big_day", 17, 12), item("job_hunt", 17, 15), item("job_hunt", 18, 15)], calendar: cal)
        XCTAssertEqual(hushed, ["job_hunt.17.15.0"])
    }
}
