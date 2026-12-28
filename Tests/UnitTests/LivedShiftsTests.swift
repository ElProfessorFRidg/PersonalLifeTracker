import XCTest
@testable import PersonalLifeTracker

/// Tes habitudes, apprises aussi sans planning rentré.
final class LivedShiftsTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(calendar, 2026, 12, 9, 12, 0) }

    /// Samedi `weeks` semaines plus tôt que le 5 décembre 2026.
    private func saturday(_ weeks: Int, _ hour: Int, _ minute: Int) -> Date {
        let first: Date = makeDate(calendar, 2026, 12, 5, hour, minute)
        return calendar.date(byAdding: .day, value: -7 * weeks, to: first) ?? first
    }

    private func session(_ weeks: Int, _ from: (Int, Int), _ to: (Int, Int)) -> SessionFact {
        return SessionFact(activity: .work, start: saturday(weeks, from.0, from.1), end: saturday(weeks, to.0, to.1))
    }

    private var lived: AppFacts {
        var facts: AppFacts = AppFacts()
        facts.sessions = [session(3, (8, 52), (15, 4)), session(2, (9, 3), (14, 58)), session(1, (8, 58), (15, 10)), session(0, (9, 1), (15, 2))]
        return facts
    }

    private func clock(_ date: Date) -> String { return Formatting.clock(date, calendar: calendar) }

    func testHoursDoneBecomeYourUsualShift() {
        let habits: [ShiftFact] = LivedShifts.habits(lived, now: now, calendar: calendar)
        XCTAssertEqual(Set(habits.map { "\(clock($0.start)) \(clock($0.end))" }), ["09:00 15:00"])
        let next: [ShiftFact] = PlanningHabits.upcoming(shifts: habits, leaves: [], from: now, days: 7, now: now, calendar: calendar)
        XCTAssertEqual(next.map { $0.start }, [makeDate(calendar, 2026, 12, 12, 9, 0)])
        XCTAssertNotNil(HorPatternRules.detect(HorPatternRules.weeks(shifts: habits, before: now, calendar: calendar)))
    }

    func testAPlannedWeekKeepsItsPlan() {
        var facts: AppFacts = lived
        facts.shifts = [ShiftFact(start: saturday(0, 10, 0), end: saturday(0, 16, 0))]
        let habits: [ShiftFact] = LivedShifts.habits(facts, now: now, calendar: calendar)
        XCTAssertEqual(habits.count, 4)
        XCTAssertEqual(habits.last.map { clock($0.start) }, "10:00")
    }

    func testABreakDoesNotCutTheDayInTwo() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [session(0, (9, 0), (12, 0)), session(0, (13, 0), (17, 0)), session(0, (20, 0), (20, 20))]
        XCTAssertEqual(LivedShifts.habits(facts, now: now, calendar: calendar).map { $0.minutes }, [480])
    }

    /// « Comme la semaine dernière » et « samedi fermeture », sans planning rentré.
    func testMessagesReadYourRealHours() {
        let monday: Date = makeDate(calendar, 2026, 12, 7, 0, 0)
        let known: [DateInterval] = LivedShifts.intervals(lived, now: now, calendar: calendar)
        let same: PlanningMessageParser.Result = PlanningMessageParser.read("Mêmes horaires que la semaine dernière", week: monday, calendar: calendar, now: now, guessesWeek: true, known: known)
        XCTAssertEqual(same.entries.flatMap { $0.ranges }.map { [$0.startMinutes, $0.endMinutes] }, [[540, 900]])
        XCTAssertEqual(ClosingHours.open(known, weekday: 5, calendar: calendar), 540)
    }

    func testNothingFromUnconfirmedOrRunning() {
        var facts: AppFacts = AppFacts()
        var doubtful: SessionFact = session(0, (9, 0), (12, 0))
        doubtful.isConfirmed = false
        facts.sessions = [doubtful, SessionFact(activity: .work, start: now.addingTimeInterval(-7_200), end: nil)]
        XCTAssertTrue(LivedShifts.habits(facts, now: now, calendar: calendar).isEmpty)
    }
}
