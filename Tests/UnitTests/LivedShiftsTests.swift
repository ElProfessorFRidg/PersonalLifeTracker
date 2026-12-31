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

    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state ^ (state >> 33)
        }
    }

    /// Trois cents historiques au hasard, nuits, coupures et changement d'heure compris : rien d'impossible n'est proposé.
    func testRandomHistoriesStaySensible() {
        for seed in 0..<300 {
            var dice: Dice = Dice(state: UInt64(seed) &* 104_729 &+ 3)
            let today: Date = makeDate(calendar, 2026, [1, 4, 10, 11][seed % 4], 14, Int.random(in: 0...23, using: &dice), 20)
            var facts: AppFacts = AppFacts()
            let places: [UUID] = [UUID(), UUID()]
            let usual: [(day: Int, hour: Int, length: Int, place: UUID)] = (0..<Int.random(in: 1...5, using: &dice)).map { _ in
                (Int.random(in: 0...6, using: &dice), Int.random(in: 5...23, using: &dice), Int.random(in: 1...10, using: &dice), places[Int.random(in: 0...1, using: &dice)])
            }
            for week in 0...13 {
                for one in usual where Int.random(in: 0...9, using: &dice) > 1 {
                    let monday: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: today, calendar: calendar), by: -week, calendar: calendar)
                    guard let day = calendar.date(byAdding: .day, value: one.day, to: monday), let hour = calendar.date(bySettingHour: one.hour, minute: 0, second: 0, of: day) else { continue }
                    let start: Date = hour.addingTimeInterval(Double(Int.random(in: -12...12, using: &dice)) * 60)
                    let end: Date = start.addingTimeInterval(Double(one.length) * 3_600 + Double(Int.random(in: -12...12, using: &dice)) * 60)
                    if end < today { facts.sessions.append(SessionFact(activity: .work, start: start, end: end, isConfirmed: Int.random(in: 0...9, using: &dice) > 0, placeID: one.place)) }
                }
            }
            facts.sessions.sort { $0.start < $1.start }
            if seed % 3 == 0 { facts.leaves = [LeaveFact(startDay: today.addingTimeInterval(2 * 86_400), endDay: today.addingTimeInterval(4 * 86_400))] }
            if seed % 5 == 0 { facts.contracts = [ContractFact(start: today.addingTimeInterval(-200 * 86_400), end: today.addingTimeInterval(3 * 86_400))] }
            let likely: [ShiftFact] = LivedShifts.likely(facts, from: today, days: 14, now: today, calendar: calendar)
            XCTAssertEqual(likely.map { $0.start }, likely.map { $0.start }.sorted(), "seed \(seed)")
            XCTAssertEqual(Set(likely.map { calendar.startOfDay(for: $0.start) }).count, likely.count, "un par jour, seed \(seed)")
            let known: Set<Int> = Set(facts.sessions.map { calendar.component(.weekday, from: $0.start.addingTimeInterval(900)) } + facts.sessions.map { calendar.component(.weekday, from: $0.start) })
            for one in likely {
                XCTAssertGreaterThan(one.start, today, "seed \(seed)")
                XCTAssertTrue((45...900).contains(one.minutes), "seed \(seed) : \(one.minutes) min")
                XCTAssertEqual(calendar.component(.minute, from: one.start) % 15, 0, "seed \(seed)")
                XCTAssertTrue(known.contains(calendar.component(.weekday, from: one.start)), "seed \(seed)")
                XCTAssertFalse(PlanningWeekRules.isOnLeave(one, leaves: facts.leaves, calendar: calendar), "seed \(seed)")
                if seed % 5 == 0 { XCTAssertLessThan(one.start, today.addingTimeInterval(5 * 86_400), "seed \(seed)") }
            }
        }
    }
}
