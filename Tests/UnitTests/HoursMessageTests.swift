import XCTest
@testable import PersonalLifeTracker

/// Le message « voici mes heures ». Semaine du lundi 28 décembre 2026 au dimanche 3 janvier 2027.
final class HoursMessageTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2027, 1, 3, 23, 0) }

    private func taf(_ month: Int, _ day: Int, _ from: Int, _ to: Int, confirmed: Bool = true, _ activity: ActivityType = .work) -> SessionFact {
        let year: Int = month == 1 ? 2027 : 2026
        return SessionFact(activity: activity, start: makeDate(cal, year, month, day, from, 0), end: makeDate(cal, year, month, day, to, 0), isConfirmed: confirmed)
    }

    private var facts: AppFacts {
        return AppFacts(sessions: [taf(12, 30, 11, 14), taf(12, 30, 18, 22), taf(12, 31, 9, 12, .education), taf(1, 1, 17, 21, confirmed: false),
                                   SessionFact(start: makeDate(cal, 2027, 1, 3, 20, 0), end: nil)], base: .exact)
    }

    private func week(study: Bool = false, clock: Bool = true) -> HoursMessage {
        return HoursMessage.make(FactPeriods.week(now, calendar: cal), isMonth: false, facts: facts, withStudy: study, withClock: clock, now: now, calendar: cal)
    }

    func testAWeekWithItsHours() {
        XCTAssertEqual(week().text, """
        Bonjour, voici mes heures du 28 décembre au 3 janvier :
        Mer. 30 déc. : 11:00 à 14:00 et 18:00 à 22:00, 7 h
        Ven. 1er janv. : 17:00 à 21:00, 4 h (à confirmer)
        Total : 11 h en 2 jours.
        """)
        XCTAssertEqual(week().minutes, 660)
        XCTAssertEqual(week().waiting, 1)
    }

    func testWithoutHoursAndWithClasses() {
        XCTAssertTrue(week(clock: false).text.contains("Mer. 30 déc. : 7 h\n"))
        XCTAssertTrue(week(study: true, clock: false).text.hasSuffix("Total : taf 11 h, cours 3 h en 3 jours."))
    }

    func testAnEmptyPeriodSaysSo() {
        let october: DateInterval = FactPeriods.month(makeDate(cal, 2026, 10, 5, 0, 0), calendar: cal)
        XCTAssertTrue(HoursMessage.make(october, isMonth: true, facts: facts, withStudy: false, withClock: true, now: now, calendar: cal).isEmpty)
        XCTAssertEqual(HoursMessage.name(october, isMonth: true, calendar: cal), "d'octobre")
        XCTAssertEqual(HoursMessage.name(FactPeriods.week(makeDate(cal, 2026, 12, 3, 0, 0), calendar: cal), isMonth: false, calendar: cal), "du 30 novembre au 6 décembre")
        XCTAssertEqual(HoursMessage.name(FactPeriods.week(makeDate(cal, 2026, 12, 23, 0, 0), calendar: cal), isMonth: false, calendar: cal), "du 21 au 27 décembre")
    }

    func testItOpensOnWhatYouSend() {
        func open(_ month: Int, _ day: Int, monthly: Bool = false) -> String {
            let found: (isMonth: Bool, offset: Int) = HoursMessage.suggested(now: makeDate(cal, 2026, month, day, 18, 0), sendsMonthly: monthly, calendar: cal)
            return "\(found.isMonth ? "mois" : "semaine") \(found.offset)"
        }
        XCTAssertEqual(open(12, 23), "semaine 0")
        XCTAssertEqual(open(12, 21), "semaine -1")
        XCTAssertEqual(open(12, 31), "mois 0")
        XCTAssertEqual(open(12, 2), "mois -1")
        XCTAssertEqual(open(12, 25, monthly: true), "mois 0")
        XCTAssertEqual(open(12, 4, monthly: true), "mois -1")
        XCTAssertEqual(SendHoursReminderRules.title(for: makeDate(cal, 2026, 12, 31, 18, 0), calendar: cal), "Tes heures de décembre")
        XCTAssertEqual(SendHoursReminderRules.title(for: makeDate(cal, 2026, 12, 1, 18, 0), calendar: cal), "Tes heures de novembre")
    }
}
