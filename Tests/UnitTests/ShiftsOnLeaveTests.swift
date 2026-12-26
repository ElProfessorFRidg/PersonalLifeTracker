import XCTest
@testable import PersonalLifeTracker

/// Un créneau posé pendant un congé reste au planning, mais personne n'y va : rien ne doit l'annoncer.
final class ShiftsOnLeaveTests: XCTestCase {
    private let cal: Calendar = Calendar.current
    /// Samedi 16 janvier 2027, le congé couvre la semaine d'après.
    private var now: Date { return makeDate(cal, 2027, 1, 16, 12, 0) }

    private func facts(isOff: Bool) -> AppFacts {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 19, 17, 0), end: makeDate(cal, 2027, 1, 19, 20, 30)),
                        ShiftFact(start: makeDate(cal, 2027, 1, 19, 20, 0), end: makeDate(cal, 2027, 1, 19, 22, 0)),
                        ShiftFact(start: makeDate(cal, 2027, 1, 30, 9, 0), end: makeDate(cal, 2027, 1, 30, 18, 0))]
        if isOff { facts.leaves = [LeaveFact(startDay: makeDate(cal, 2027, 1, 18, 0, 0), endDay: makeDate(cal, 2027, 1, 24, 0, 0))] }
        return facts
    }

    func testTheWeekToShareIsTheOneYouWork() {
        XCTAssertEqual(AppPage.weekToShare(facts(isOff: false), now: now, calendar: cal), makeDate(cal, 2027, 1, 18, 0, 0))
        XCTAssertEqual(AppPage.weekToShare(facts(isOff: true), now: now, calendar: cal), makeDate(cal, 2027, 1, 25, 0, 0))
    }

    func testNobodyTakesAShiftYouAlreadyHaveOff() {
        XCTAssertEqual(Starters.swaps(facts: facts(isOff: false), now: now, calendar: cal).count, 3)
        XCTAssertEqual(Starters.swaps(facts: facts(isOff: true), now: now, calendar: cal).count, 1)
    }

    func testNoClashAndNoDelayOnADayOff() {
        XCTAssertEqual(ContratWork.overlaps(facts: facts(isOff: false), since: now, now: now, calendar: cal).count, 1)
        XCTAssertTrue(ContratWork.overlaps(facts: facts(isOff: true), since: now, now: now, calendar: cal).isEmpty)
        let evening: Date = makeDate(cal, 2027, 1, 19, 16, 0)
        XCTAssertNotNil(QuoDelayRules.shift(facts: facts(isOff: false), now: evening, calendar: cal))
        XCTAssertNil(QuoDelayRules.shift(facts: facts(isOff: true), now: evening, calendar: cal))
    }

    func testTheWeekBeforeAnExamCountsOnlyRealWork() {
        let week: DateInterval = FactPeriods.week(makeDate(cal, 2027, 1, 19, 0, 0), calendar: cal)
        XCTAssertEqual(ExamBudgetRules.workMinutes(facts: facts(isOff: false), week: week, now: now, calendar: cal), 330)
        XCTAssertEqual(ExamBudgetRules.workMinutes(facts: facts(isOff: true), week: week, now: now, calendar: cal), 0)
    }
}
