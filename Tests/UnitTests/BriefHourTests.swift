import XCTest
@testable import PersonalLifeTracker

/// Le brief ne se perd plus dans les heures calmes, et ne réveille pas après une nuit.
final class BriefHourTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { return makeDate(cal, 2027, 1, day, hour, minute) }

    /// Silence de 22 h à 5 h au départ, `until` quand il a été réglé plus tard.
    private func briefs(_ shifts: [ShiftFact], now: Date, leave: Double? = nil, until: Int = 5) -> [ModuleReminder] {
        var facts: AppFacts = AppFacts()
        facts.shifts = shifts
        return QuoBriefRules.reminders(facts: facts, settings: QuoBriefSettings(), now: now, calendar: cal,
                                       isQuiet: { let hour: Int = self.cal.component(.hour, from: $0); return hour >= 22 || hour < until },
                                       departure: { (one: ShiftFact) -> Date? in leave.map { one.start.addingTimeInterval(-$0 * 60) } })
    }

    func testClassesAtEightWithATripWaitForTheEndOfTheSilence() {
        let list = briefs([ShiftFact(start: at(12, 8), end: at(12, 17), activity: .education)], now: at(11, 12), leave: 40, until: 7)
        XCTAssertEqual(list.map { $0.date }, [at(12, 7)])
        XCTAssertEqual(list.first?.title, "Ta journée")
    }

    func testAnEarlyShiftIsSaidTheEveningBefore() {
        let early: [ShiftFact] = [ShiftFact(start: at(12, 6), end: at(12, 13))]
        let list = briefs(early, now: at(11, 12))
        XCTAssertEqual(list.map { $0.date }, [at(11, 20)])
        XCTAssertEqual(list.first?.title, "Demain")
        XCTAssertEqual(list.first?.body, "Taf 06:00 à 13:00.")
        XCTAssertEqual(briefs([ShiftFact(start: at(12, 7), end: at(12, 13))], now: at(11, 12)).map { $0.date }, [at(12, 6)], "Le temps de le lire")
        // La veille est passée : rien à six heures du matin.
        XCTAssertTrue(briefs(early, now: at(11, 21)).isEmpty)
    }

    func testNotDuringTheSleepAfterANight() {
        let nights: [ShiftFact] = [11, 12].map { ShiftFact(start: at($0, 21), end: at($0 + 1, 5)) }
        XCTAssertEqual(briefs(nights, now: at(11, 8)).map { $0.date }, [at(11, 10), at(12, 13)])
    }
}
