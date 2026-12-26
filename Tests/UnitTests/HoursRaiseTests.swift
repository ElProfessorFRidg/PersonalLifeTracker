import XCTest
@testable import PersonalLifeTracker

final class HoursRaiseTests: XCTestCase {

    private let cal: Calendar = TestCalendar.paris
    /// Un mercredi.
    private var now: Date { return makeDate(cal, 2026, 12, 23, 12, 0) }

    /// `hours[0]` : la semaine dernière, puis en remontant. Une session par semaine, le mardi.
    private func facts(_ hours: [Int], contract weekly: Double = 13, kind: ContractKind = .cdi, start: Date? = nil) -> AppFacts {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(kind: kind, start: start ?? makeDate(cal, 2026, 1, 5, 0, 0), weeklyHours: weekly)]
        facts.sessions = hours.enumerated().compactMap { (index: Int, count: Int) -> SessionFact? in
            guard count > 0, let day = cal.date(byAdding: .day, value: -8 - 7 * index, to: makeDate(cal, 2026, 12, 23, 6, 0)) else { return nil }
            return SessionFact(activity: .work, start: day, end: day.addingTimeInterval(Double(count) * 3600))
        }.reversed()
        return facts
    }

    private func raise(_ facts: AppFacts) -> HoursRaise? { return HoursRaise.current(facts, now: now, calendar: cal) }

    func testTwelveWeeksRaiseTheContract() {
        let found: HoursRaise? = raise(facts([16, 14, 16, 14, 16, 14, 16, 14, 16, 14, 16, 14, 1, 1, 1]))
        XCTAssertEqual(found?.averageMinutes, 15 * 60)
        XCTAssertEqual(found?.weeks.count, 12)
        XCTAssertEqual(found?.isDue, true)
        // Une minute sous les deux heures de plus en moyenne : rien.
        XCTAssertNil(raise(facts([16, 14, 16, 14, 16, 14, 16, 14, 16, 14, 16, 13])))
        XCTAssertNil(raise(facts([])))
    }

    /// Un congé coupe la période : douze semaines parmi quinze suffisent.
    func testALeaveDoesNotBreakTheCount() {
        var cut: AppFacts = facts([16, 16, 0, 0, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16])
        XCTAssertNil(raise(cut))
        cut.leaves = [LeaveFact(startDay: makeDate(cal, 2026, 11, 23, 0, 0), endDay: makeDate(cal, 2026, 12, 6, 0, 0), kind: "sick")]
        XCTAssertEqual(raise(cut)?.averageMinutes, 16 * 60)
        XCTAssertEqual(raise(cut)?.isDue, true)
    }

    func testAYoungContractShowsTheWay() {
        let young: HoursRaise? = raise(facts([16, 16, 16, 16, 16], start: makeDate(cal, 2026, 11, 16, 0, 0)))
        XCTAssertEqual(young?.weeks.count, 5)
        XCTAssertEqual(young?.isDue, false)
        XCTAssertNil(HoursRaise.nudge(facts([16, 16, 16, 16, 16], start: makeDate(cal, 2026, 11, 16, 0, 0)), now: now, calendar: cal))
    }

    func testOnlyPartTimeJobsCount() {
        let hours: [Int] = Array(repeating: 40, count: 12)
        XCTAssertNil(raise(facts(hours, contract: 35)))
        XCTAssertNil(raise(facts(hours, kind: .stage)))
        XCTAssertNotNil(raise(facts(hours, contract: 24)))
    }

    func testNudgeAndMessageSayTheSameHours() {
        let mine: AppFacts = facts(Array(repeating: 16, count: 12))
        XCTAssertEqual(HoursRaise.nudge(mine, now: now, calendar: cal)?.title, "Ton contrat devrait passer à \(Formatting.duration(minutes: 960))")
        var known: WorkMessageFacts = WorkMessageFacts.make(facts: mine, boss: "", me: "", now: now, calendar: cal)
        (known.averageMinutes, known.contractMinutes) = (960, 780)
        let line: String = WorkMessage.text(.raiseHours, facts: known, formal: true, delay: 0, day: now, now: now, calendar: cal)
        XCTAssertTrue(line.contains("j'ai fait \(Formatting.duration(minutes: 960)) par semaine en moyenne, pour un contrat de \(Formatting.duration(minutes: 780))"), line)
    }
}
