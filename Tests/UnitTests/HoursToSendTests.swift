import XCTest
@testable import PersonalLifeTracker

/// La période de paie : dite d'une phrase, puis suivie par ce qui s'envoie.
final class HoursToSendTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func at(_ year: Int, _ month: Int, _ day: Int) -> Date { return makeDate(calendar, year, month, day, 10, 0) }

    func testThePeriodIsSaidInOneSentence() {
        for text in ["ma paie va du 21 au 20", "ma période de paie c'est du 21 au 20", "les heures sont comptées du 21 au 20", "la paie s'arrête le 20"] {
            XCTAssertEqual(HoursToSend.closingDay(text), 20, text)
        }
        XCTAssertEqual(HoursToSend.closingDay("je suis payé du 26 au 25"), 25)
        XCTAssertEqual(HoursToSend.closingDay("ma paie va du 1er au 31"), 0)
        for other in ["combien d'heures du 21 au 20", "ma paie du 21 décembre au 20 janvier", "ma paie va du 5 au 20", "je suis payé le 5", "ma paie va du 21 au 20 ?", "congé payé du 21 au 25"] {
            XCTAssertNil(HoursToSend.closingDay(other), other)
        }
        XCTAssertEqual(HoursToSend.closingTitle(20), "Paie du 21 au 20")
    }

    func testTheFirstOfTheMonthSendsTheMonthBefore() {
        let january: DateInterval = HoursToSend.interval(now: at(2027, 1, 1), closingDay: 0, calendar: calendar)
        XCTAssertEqual(january.start, makeDate(calendar, 2026, 12, 1, 0, 0))
        XCTAssertEqual(january.end, makeDate(calendar, 2027, 1, 1, 0, 0))
        XCTAssertNil(HoursToSend.span(january, calendar: calendar))
        XCTAssertEqual(HoursToSend.interval(now: at(2027, 1, 12), closingDay: 0, calendar: calendar).start, makeDate(calendar, 2027, 1, 1, 0, 0))
        for (day, expected) in [(1, true), (2, false), (15, false), (29, false), (30, true), (31, true)] {
            XCTAssertEqual(HoursToSend.isTime(now: at(2027, 1, day), closingDay: 0, calendar: calendar), expected, "\(day)")
        }
    }

    func testAPeriodThatEndsOnThe20th() {
        let period: DateInterval = HoursToSend.interval(now: at(2027, 1, 20), closingDay: 20, calendar: calendar)
        XCTAssertEqual(period.start, makeDate(calendar, 2026, 12, 21, 0, 0))
        XCTAssertEqual(period.end, makeDate(calendar, 2027, 1, 21, 0, 0))
        XCTAssertEqual(HoursToSend.span(period, calendar: calendar), "du 21 au 20")
        XCTAssertTrue(HoursToSend.isTime(now: at(2027, 1, 20), closingDay: 20, calendar: calendar))
        XCTAssertFalse(HoursToSend.isTime(now: at(2027, 1, 31), closingDay: 20, calendar: calendar))
    }

    /// La proposition de l'Accueil suit la même période.
    func testTheHomeSuggestionFollowsThePeriod() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(calendar, 2026, 9, 1, 0, 0), weeklyHours: 20)]
        facts.sessions = [makeDate(calendar, 2026, 12, 18, 10, 0), makeDate(calendar, 2026, 12, 28, 10, 0), makeDate(calendar, 2027, 1, 12, 10, 0)].map { SessionFact(start: $0, end: $0.addingTimeInterval(4 * 3600)) }
        func pick(_ closing: Int, _ now: Date) -> SmartPick? {
            return SmartPicks.list(spot: .home, facts: facts, nudges: [], context: SmartContext(active: [], closingDay: closing), now: now, calendar: calendar).first { $0.moduleID == "proof_pack" }
        }
        XCTAssertEqual(pick(20, at(2027, 1, 20))?.title, "Tes heures du 21 au 20")
        XCTAssertEqual(pick(20, at(2027, 1, 20))?.reason.hasPrefix("8"), true)
        XCTAssertNil(pick(0, at(2027, 1, 20)))
        XCTAssertEqual(pick(0, at(2027, 1, 1))?.title, "Tes heures de décembre")
    }

    /// Le 1er janvier, Bilans s'ouvre sur décembre et sur 2026.
    func testTheRecapOpensOnWhatIsFilled() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [3, 10, 18].map { makeDate(calendar, 2026, 12, $0, 10, 0) }.map { SessionFact(start: $0, end: $0.addingTimeInterval(4 * 3600)) }
        XCTAssertEqual(BilansStats.opening(isYear: false, facts: facts, now: at(2027, 1, 1), calendar: calendar), -1)
        XCTAssertEqual(BilansStats.opening(isYear: true, facts: facts, now: at(2027, 1, 1), calendar: calendar), -1)
        XCTAssertEqual(BilansStats.opening(isYear: false, facts: facts, now: at(2026, 12, 20), calendar: calendar), 0)
        XCTAssertEqual(BilansStats.opening(isYear: false, facts: facts, now: at(2027, 3, 1), calendar: calendar), 0)
    }
}
