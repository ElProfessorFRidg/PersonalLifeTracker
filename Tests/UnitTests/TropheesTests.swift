import XCTest
@testable import PersonalLifeTracker

final class TropheesTests: XCTestCase {
    private var paris: Calendar {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris")!
        return c
    }

    private func at(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        return paris.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func session(_ month: Int, _ day: Int, _ from: Int, _ to: Int, _ activity: ActivityType = .work, minute: Int = 0, confirmed: Bool = true) -> SessionFact {
        return SessionFact(activity: activity, start: at(month, day, from, minute), end: at(month, day, to), isConfirmed: confirmed)
    }

    private func trophies(_ facts: AppFacts) -> [Trophee] {
        return Trophees.all(facts: facts, now: at(12, 25, 12), calendar: paris)
    }

    private func find(_ kind: TropheeKind, _ facts: AppFacts) -> Trophee? { return trophies(facts).first(where: { $0.kind == kind }) }

    func testHoursGiveTheDayEachStepWasReached() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [session(10, 5, 10, 16), session(10, 7, 10, 15), session(10, 9, 10, 14)]
        let hours: Trophee? = find(.hours, facts)
        XCTAssertEqual(hours?.count, 15)
        XCTAssertEqual(hours?.dates, [at(10, 7)])
        XCTAssertEqual(hours?.next, 50)
        XCTAssertEqual(hours?.progress ?? 0, 0.125, accuracy: 0.001)
        XCTAssertEqual(hours?.metal, "Bronze")
    }

    /// Pas confirmée, pas comptée.
    func testOnlyConfirmedSessionsCount() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [session(10, 5, 10, 22, confirmed: false)]
        XCTAssertEqual(find(.hours, facts)?.count, 0)
        XCTAssertEqual(find(.days, facts)?.isUnlocked, false)
    }

    func testEveningsMorningsSundaysAndHolidays() {
        var facts: AppFacts = AppFacts()
        // 11 octobre : dimanche. 11 novembre : férié.
        facts.sessions = [session(10, 11, 17, 21), session(10, 12, 7, 12, minute: 30), session(11, 11, 9, 12)]
        XCTAssertEqual(find(.evenings, facts)?.count, 1)
        XCTAssertEqual(find(.mornings, facts)?.count, 1)
        XCTAssertEqual(find(.sundays, facts)?.dates, [at(10, 11)])
        XCTAssertEqual(find(.holidays, facts)?.dates, [at(11, 11)])
    }

    func testOnTimeMeansBeforeOrTwoMinutesAfter() {
        let shift: ShiftFact = ShiftFact(start: at(10, 5, 14), end: at(10, 5, 18))
        XCTAssertTrue(Trophees.isOnTime(session(10, 5, 13, 18, minute: 50), shifts: [shift]))
        XCTAssertTrue(Trophees.isOnTime(session(10, 5, 14, 18, minute: 2), shifts: [shift]))
        XCTAssertFalse(Trophees.isOnTime(session(10, 5, 14, 18, minute: 3), shifts: [shift]))
        XCTAssertFalse(Trophees.isOnTime(session(10, 6, 14, 18), shifts: [shift]))
    }

    /// Entre deux jours de taf. Un créneau sans réponse ou une maladie n'est pas une pause, un congé si.
    func testPausesStayBetweenTwoWorkDays() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [session(10, 5, 10, 14), session(10, 12, 10, 14)]
        XCTAssertEqual(find(.rest, facts)?.count, 6)
        XCTAssertEqual(find(.rest, facts)?.dates, [at(10, 8), at(10, 10)])
        XCTAssertEqual(find(.weekends, facts)?.count, 1)
        facts.shifts = [ShiftFact(start: at(10, 10, 10), end: at(10, 10, 14))]
        XCTAssertEqual(find(.rest, facts)?.count, 4)
        XCTAssertEqual(find(.weekends, facts)?.count, 0)
        facts.leaves = [LeaveFact(startDay: at(10, 10), endDay: at(10, 10), kind: "paid")]
        XCTAssertEqual(find(.rest, facts)?.count, 6)
        facts.leaves = [LeaveFact(startDay: at(10, 6), endDay: at(10, 11), kind: "sick")]
        XCTAssertEqual(find(.rest, facts)?.count, 0)
    }

    /// Le vendredi 9 octobre 2026 de 22 h à 6 h : pas un week-end sacré.
    func testAFridayNightIsNotAFreeWeekend() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [session(10, 5, 10, 14), SessionFact(start: at(10, 9, 22), end: at(10, 10, 6)), session(10, 12, 10, 14)]
        XCTAssertEqual(find(.weekends, facts)?.count, 0)
        facts.sessions[1] = SessionFact(start: at(10, 9, 18), end: at(10, 9, 23))
        XCTAssertEqual(find(.weekends, facts)?.count, 1)
    }

    func testStudyOnlyShowsToStudents() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [session(10, 5, 10, 14)]
        XCTAssertNil(find(.study, facts))
        XCTAssertNil(find(.both, facts))
        facts.sessions = [session(10, 5, 8, 12, .education), session(10, 5, 14, 18)]
        XCTAssertEqual(find(.both, facts)?.dates, [at(10, 5)])
        XCTAssertEqual(find(.study, facts)?.count, 4)
    }

    func testFullContractWeeks() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: at(9, 1), weeklyHours: 10)]
        facts.sessions = [session(10, 5, 8, 14), session(10, 6, 8, 13), session(10, 12, 8, 14)]
        XCTAssertEqual(find(.contract, facts)?.count, 1)
        facts.contracts = []
        XCTAssertNil(find(.contract, facts))
    }

    /// La première visite n'annonce rien, un palier de plus s'annonce une fois.
    func testNewStepsAreAnnouncedOnce() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [session(10, 5, 10, 14)]
        let before: [Trophee] = trophies(facts)
        XCTAssertEqual(Trophees.fresh(before, stored: nil), [])
        let stored: String = Trophees.stored(before)
        XCTAssertEqual(Trophees.fresh(before, stored: stored), [])
        facts.sessions.append(session(10, 6, 10, 17))
        XCTAssertEqual(Trophees.fresh(trophies(facts), stored: stored).map { $0.kind }, [.hours])
    }

    /// Un congé baisse les heures attendues : la semaine peut être remplie avec moins.
    func testALeaveLowersTheContractWeek() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: at(9, 1), weeklyHours: 14)]
        facts.sessions = [session(10, 5, 8, 14), session(10, 6, 8, 12)]
        XCTAssertEqual(find(.contract, facts)?.count, 0)
        facts.leaves = [LeaveFact(startDay: at(10, 7), endDay: at(10, 11), kind: "paid")]
        let week: DateInterval = FactPeriods.week(at(10, 5), calendar: paris)
        let target: Int? = ContractHoursInputs.target(facts: facts, week: week, now: at(12, 25), calendar: paris)?.minutes
        XCTAssertEqual(find(.contract, facts)?.count, (target.map { $0 <= 600 } ?? false) ? 1 : 0)
        // La semaine en cours n'est pas finie.
        facts.leaves = []
        facts.sessions = [session(12, 21, 6, 14), session(12, 22, 6, 14)]
        XCTAssertEqual(find(.contract, facts)?.count, 0)
    }

    /// Changement d'heure et passage d'année : ni jour perdu, ni semaine en double.
    func testDaysAndWeeksSurviveClockChanges() {
        var facts: AppFacts = AppFacts()
        facts.sessions = (19...31).map { session(10, $0, 10, 12) } + [session(11, 1, 10, 12)]
        XCTAssertEqual(find(.days, facts)?.count, 14)
        XCTAssertEqual(find(.weeks, facts)?.count, 2)
        XCTAssertEqual(find(.sundays, facts)?.count, 2)
        XCTAssertEqual(find(.rest, facts)?.count, 0)
    }

    func testEveryTrophyHasItsWordsAndRisingSteps() {
        for kind in TropheeKind.allCases {
            XCTAssertEqual(kind.levels, kind.levels.sorted())
            XCTAssertEqual(Set(kind.levels).count, kind.levels.count)
            XCTAssertLessThanOrEqual(kind.levels.count, Trophees.metals.count)
            XCTAssertLessThanOrEqual(kind.title.count, 18, kind.title)
            for level in kind.levels { XCTAssertTrue(kind.text(level).hasPrefix("\(level)"), kind.text(level)) }
        }
        XCTAssertEqual(TropheeKind.sundays.text(1), "1 dimanche au taf")
        XCTAssertEqual(TropheeKind.sundays.text(5), "5 dimanches au taf")
        XCTAssertEqual(TropheeKind.hours.missing(12), "encore 12 h")
        XCTAssertEqual(Set(TropheeKind.allCases.map { $0.title }).count, TropheeKind.allCases.count)
    }

    func testTheClosestOneIsShown() {
        var facts: AppFacts = AppFacts()
        XCTAssertNil(Trophees.closest(trophies(facts)))
        facts.sessions = (5...13).map { session(10, $0, 10, 11) }
        XCTAssertEqual(Trophees.closest(trophies(facts))?.kind, .hours)
    }
}
