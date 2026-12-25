import XCTest
@testable import PersonalLifeTracker

final class LeaveIdeasTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    /// Mercredi 6 janvier 2027.
    private var now: Date { return makeDate(cal, 2027, 1, 6, 10, 0) }

    /// Huit semaines de taf le vendredi, samedi et dimanche soir.
    private var facts: AppFacts {
        var facts: AppFacts = AppFacts()
        let friday: Date = makeDate(cal, 2026, 11, 13, 18, 0)
        facts.sessions = (0..<8).flatMap { (week: Int) -> [SessionFact] in
            (0..<3).compactMap { (day: Int) -> SessionFact? in
                guard let start = cal.date(byAdding: .day, value: week * 7 + day, to: friday) else { return nil }
                return SessionFact(start: start, end: start.addingTimeInterval(3 * 3600))
            }
        }
        return facts
    }

    private func best(_ facts: AppFacts, planned: [Date] = [], remaining: Double = 20, isSchoolBreak: ((Date) -> Bool)? = nil) -> [LeaveIdea] {
        return LeaveIdeas.best(facts: facts, planned: planned, remaining: remaining, unit: .ouvrable, isSchoolBreak: isSchoolBreak, now: now, calendar: cal)
    }

    func testUsualDaysComeFromTheLastWeeks() {
        XCTAssertEqual(LeaveIdeas.usualWeekdays(facts: facts, now: now, calendar: cal), [6, 7, 1])
        XCTAssertEqual(LeaveIdeas.usualWeekdays(facts: AppFacts(), now: now, calendar: cal), [])
    }

    func testAShortLeaveStartsOnAWorkingDay() throws {
        let idea: LeaveIdea = try XCTUnwrap(best(facts).first)
        // Lundi à jeudi sont déjà libres : poser le vendredi suffit.
        XCTAssertEqual(cal.component(.weekday, from: idea.start), 6)
        XCTAssertGreaterThanOrEqual(idea.start, makeDate(cal, 2027, 1, 20, 0, 0))
        XCTAssertEqual(idea.days.first, .work)
        XCTAssertEqual(idea.days.last, .work)
        XCTAssertEqual(idea.days.count, idea.restDays + 2)
        XCTAssertEqual(idea.cost, LeaveRules.countedDays(from: idea.start, to: idea.end, unit: .ouvrable, calendar: cal))
        XCTAssertEqual(cal.date(byAdding: .day, value: idea.restDays, to: idea.restStart), cal.date(byAdding: .day, value: 1, to: idea.end))
    }

    func testThreeIdeasNeverOverlap() {
        let ideas: [LeaveIdea] = best(facts)
        XCTAssertEqual(ideas.count, 3)
        for (a, b) in zip(ideas, ideas.dropFirst()) { XCTAssertLessThan(a.end, b.restStart) }
        XCTAssertTrue(ideas.contains { $0.restDays >= 14 })
        XCTAssertTrue(ideas.allSatisfy { $0.restDays >= $0.cost + 2 })
    }

    func testNeverMoreThanTheBalanceAndNeverOnAnotherLeave() {
        XCTAssertTrue(best(facts, remaining: 0.5).isEmpty)
        XCTAssertTrue(best(facts, remaining: 3).allSatisfy { $0.cost <= 3 })
        var away: AppFacts = facts
        away.leaves = [LeaveFact(startDay: makeDate(cal, 2027, 1, 1, 0, 0), endDay: makeDate(cal, 2027, 12, 31, 0, 0), kind: "paid")]
        XCTAssertTrue(best(away).isEmpty)
        XCTAssertTrue(best(AppFacts()).isEmpty)
    }

    func testSchoolHolidaysComeFirst() {
        let from: Date = makeDate(cal, 2027, 2, 13, 0, 0)
        let to: Date = makeDate(cal, 2027, 2, 28, 0, 0)
        func touching(_ ideas: [LeaveIdea]) -> Int { return ideas.filter { $0.restStart <= to && $0.end >= from }.count }
        XCTAssertGreaterThanOrEqual(touching(best(facts, isSchoolBreak: { $0 >= from && $0 <= to })), 1)
        let short: LeaveIdea? = best(facts, isSchoolBreak: { $0 >= from && $0 <= to }).first { $0.cost <= 3 }
        XCTAssertGreaterThanOrEqual(short?.start ?? .distantPast, from)
    }

    func testAKnownPlanningBeatsTheHabit() {
        // Cette semaine-là, un seul créneau, le mardi : vendredi est déjà libre.
        let tuesday: Date = makeDate(cal, 2027, 1, 26, 18, 0)
        for idea in best(facts, planned: [tuesday]) where idea.start < makeDate(cal, 2027, 2, 1, 0, 0) && idea.end >= makeDate(cal, 2027, 1, 25, 0, 0) {
            XCTAssertNotEqual(cal.component(.weekday, from: idea.start), 7)
        }
        XCTAssertFalse(best(facts, planned: [tuesday]).isEmpty)
    }
}
