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
        // 10 h 49 faites, 4 h 48 à venir, contrat de 13 h : 15 h 37, dépasse de 2 h 37.
        let plan: StatsWeekPlan = StatsWeekPlan(doneSeconds: 38_940, remainingByDay: [0, 0, 0, 0, 17_280, 0, 0], targetSeconds: 46_800)
        XCTAssertEqual(plan.plannedSeconds, 56_220)
        XCTAssertEqual(plan.overSeconds, 9_420)
        XCTAssertNil(plan.leftSeconds)
    }

    func testUnderContractGivesOnlyWhatIsLeft() {
        let plan: StatsWeekPlan = StatsWeekPlan(doneSeconds: 36_000, remainingByDay: [3_600], targetSeconds: 46_800)
        XCTAssertNil(plan.overSeconds)
        XCTAssertEqual(plan.leftSeconds, 10_800)
    }

    func testExactlyTheContractIsNotOver() {
        let plan: StatsWeekPlan = StatsWeekPlan(doneSeconds: 46_800, remainingByDay: [], targetSeconds: 46_800)
        XCTAssertNil(plan.overSeconds)
        XCTAssertEqual(plan.leftSeconds, 0)
    }

    func testWithoutContractThereIsNoGap() {
        let plan: StatsWeekPlan = StatsWeekPlan(doneSeconds: 7_200, remainingByDay: [3_600], targetSeconds: nil)
        XCTAssertNil(plan.overSeconds)
        XCTAssertNil(plan.leftSeconds)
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
}
