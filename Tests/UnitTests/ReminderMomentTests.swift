import XCTest
@testable import PersonalLifeTracker

/// Un rappel tranquille attend la fin du créneau, sans jamais changer de jour.
final class ReminderMomentTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { return makeDate(cal, 2027, 1, day, hour, minute) }

    private func moved(_ date: Date, _ shifts: [ShiftFact], key: String = "a") -> Date? {
        return ReminderMoment.free([ModuleReminder(key: key, date: date, title: "", body: "")], shifts: shifts, now: at(10, 8), calendar: cal).first?.date
    }

    func testItWaitsForTheEndOfTheShift() {
        XCTAssertEqual(moved(at(12, 18), []), at(12, 18))
        XCTAssertEqual(moved(at(12, 18), [ShiftFact(start: at(12, 9), end: at(12, 17))]), at(12, 18))
        XCTAssertEqual(moved(at(12, 18), [ShiftFact(start: at(12, 14), end: at(12, 20))]), at(12, 20, 15))
        XCTAssertEqual(moved(at(12, 18), [ShiftFact(start: at(12, 17), end: at(12, 19), activity: .education)]), at(12, 19, 15))
    }

    func testALateShiftHasItBefore() {
        XCTAssertEqual(moved(at(12, 18), [ShiftFact(start: at(12, 14), end: at(12, 23))]), at(12, 13))
        // Toute la journée au taf : l'heure d'origine.
        XCTAssertEqual(moved(at(12, 18), [ShiftFact(start: at(12, 9), end: at(12, 22))]), at(12, 18))
    }

    func testNotDuringTheSleepAfterANight() {
        XCTAssertEqual(moved(at(13, 12), [ShiftFact(start: at(12, 21), end: at(13, 5))]), at(13, 13))
    }

    func testAChosenHourDoesNotMove() {
        let shift: [ShiftFact] = [ShiftFact(start: at(12, 14), end: at(12, 20))]
        XCTAssertEqual(moved(at(12, 18), shift, key: Todos.askedKey + "1"), at(12, 18))
        XCTAssertEqual(moved(at(12, 18), shift, key: "x-soon"), at(12, 18))
    }
}
