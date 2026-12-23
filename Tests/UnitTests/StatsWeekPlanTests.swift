import XCTest
@testable import PersonalLifeTracker

final class StatsWeekPlanTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func shift(_ day: Int, _ from: Int, _ to: Int, activity: ActivityType = .work) -> ShiftFact {
        return ShiftFact(start: makeDate(cal, 2026, 11, day, from, 0), end: makeDate(cal, 2026, 11, day, to, 0), activity: activity)
    }

    private func nov16(_ hour: Int, _ minute: Int) -> Date { return makeDate(cal, 2026, 11, 16, hour, minute) }
    private func nov17(_ hour: Int, _ minute: Int) -> Date { return makeDate(cal, 2026, 11, 17, hour, minute) }

    func testPlannedOverContractGivesOnlyTheExcess() {
        // 10 h 49 faites, 4 h 48 à venir, contrat de 13 h : 15 h 37, 2 h 37 en plus.
        let plan: StatsWeekPlan = StatsWeekPlan(doneSeconds: 38_940, remainingByDay: [0, 0, 0, 0, 17_280, 0, 0], targetSeconds: 46_800)
        XCTAssertEqual(plan.plannedSeconds, 56_220)
        XCTAssertEqual(plan.gap(isFinished: false), .more(157))
    }

    /// 10 h faites, 1 h prévue, contrat de 13 h : 2 h manquent au planning. Semaine finie : 3 h en moins.
    func testUnderContractGivesOnlyWhatIsMissing() {
        let plan: StatsWeekPlan = StatsWeekPlan(doneSeconds: 36_000, remainingByDay: [3_600], targetSeconds: 46_800)
        XCTAssertEqual(plan.gap(isFinished: false), .less(120))
        XCTAssertEqual(plan.gap(isFinished: true), .less(180))
    }

    func testExactlyTheContractIsNotOver() {
        let plan: StatsWeekPlan = StatsWeekPlan(doneSeconds: 46_800, remainingByDay: [], targetSeconds: 46_800)
        XCTAssertEqual(plan.gap(isFinished: false), .even)
    }

    func testWithoutContractThereIsNoGap() {
        let plan: StatsWeekPlan = StatsWeekPlan(doneSeconds: 7_200, remainingByDay: [3_600], targetSeconds: nil)
        XCTAssertNil(plan.gap(isFinished: false))
        XCTAssertEqual(plan.plannedSeconds, 10_800)
    }

    func testRemainingCountsOnlyWhatIsStillToCome() {
        // Lundi 16, 12:00. Matin déjà passé, créneau en cours compté à partir de maintenant, nuit coupée à minuit.
        let days: [Date] = [16, 17, 18].map { makeDate(cal, 2026, 11, $0, 0, 0) }
        let night: ShiftFact = ShiftFact(start: nov16(22, 0), end: nov17(2, 0))
        let shifts: [ShiftFact] = [shift(16, 8, 10), shift(16, 11, 14), night, shift(17, 9, 10, activity: .education)]
        let result: [Int] = StatsWeekPlan.remaining(days: days, shifts: shifts, activity: .work, now: nov16(12, 0), calendar: cal)
        XCTAssertEqual(result, [7_200 + 7_200, 7_200, 0])
    }

    // MARK: Le mois, par semaine

    /// Deux samedis de 6 h en novembre, un de 4 h en octobre : 6 h par semaine, pas 12 h contre 4 h.
    func testMonthIsComparedByWholeWeeks() {
        func work(_ month: Int, _ day: Int, _ hours: Int, activity: ActivityType = .work) -> DaySessionInput {
            return DaySessionInput(start: makeDate(cal, 2026, month, day, 9, 0), end: makeDate(cal, 2026, month, day, 9 + hours, 0), activity: activity)
        }
        // Le samedi 31 octobre est dans la semaine du jeudi 29 octobre. Mardi 17 novembre : semaine en cours, laissée de côté.
        let inputs: [DaySessionInput] = [work(10, 31, 4), work(11, 7, 6), work(11, 14, 6), work(11, 17, 3), work(11, 10, 2, activity: .education)]
        func pace(_ month: Int, leaves: [LeaveFact] = []) -> StatsMonthPace {
            return StatsMonthPace.of(month: makeDate(cal, 2026, month, 1, 0, 0), inputs: inputs, leaves: leaves, base: .exact, now: nov17(20, 0), calendar: cal)
        }
        XCTAssertEqual(pace(11), StatsMonthPace(workSeconds: 21_600, studySeconds: 7_200))
        XCTAssertEqual(pace(10), StatsMonthPace(workSeconds: 14_400, studySeconds: nil))
        XCTAssertEqual(pace(9), StatsMonthPace(workSeconds: nil, studySeconds: nil))
        // Une semaine avec un congé ne fait pas baisser le rythme.
        let day: Date = makeDate(cal, 2026, 11, 4, 0, 0)
        XCTAssertEqual(pace(11, leaves: [LeaveFact(startDay: day, endDay: day)]).workSeconds, 21_600)
        XCTAssertEqual(StatsMonthPace.gapText(21_600, before: 14_400, month: "octobre"), "2 h 00 de plus qu'en octobre")
        XCTAssertEqual(StatsMonthPace.gapText(7_200, before: 14_400, month: "octobre"), "2 h 00 de moins qu'en octobre")
        XCTAssertEqual(StatsMonthPace.gapText(7_200, before: 7_200, month: "octobre"), "Comme en octobre")
        XCTAssertNil(StatsMonthPace.gapText(7_200, before: nil, month: "octobre"))
    }
}
