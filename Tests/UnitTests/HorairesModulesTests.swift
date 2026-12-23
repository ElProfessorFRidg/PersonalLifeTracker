import XCTest
@testable import PersonalLifeTracker

final class HorairesModulesTests: XCTestCase {
    private let cal = TestCalendar.utc

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 11) -> Date {
        return makeDate(cal, 2026, month, day, hour, minute)
    }

    private func shift(_ day: Int, _ from: Int, _ to: Int, month: Int = 11) -> ShiftFact {
        return ShiftFact(start: at(day, from, month: month), end: at(day, to, month: month))
    }

    func testBlockedEveningTouchesOnlyOverlappingShift() {
        var block = HorBlock(startDay: at(16, 0), endDay: at(30, 0))
        block.startMinute = 18 * 60
        block.endMinute = 23 * 60
        block.weekdays = [2] // mercredi 18
        let hit = HorBlockedRules.conflicts([block], shifts: [shift(18, 14, 18), shift(18, 17, 19), shift(19, 19, 21)],
                                            now: at(16, 8), calendar: cal)
        XCTAssertEqual(hit.map { $0.start }, [at(18, 17)])
    }

    func testTwoWeekCycleIsDetectedAndContinued() {
        // Lundis 5, 12, 19, 26 octobre, 2 et 9 novembre : A B A B A B.
        let mondays = [(5, 10), (12, 10), (19, 10), (26, 10), (2, 11), (9, 11)]
        var shifts: [ShiftFact] = []
        for (i, m) in mondays.enumerated() {
            shifts.append(i % 2 == 0 ? shift(m.0, 8, 12, month: m.1) : shift(m.0, 14, 20, month: m.1))
        }
        let weeks = HorPatternRules.weeks(shifts: shifts, before: at(16, 9), calendar: cal)
        XCTAssertEqual(weeks.count, 6)
        let pattern = HorPatternRules.detect(weeks)
        XCTAssertEqual(pattern?.period, 2)
        XCTAssertEqual(pattern?.matches, 4)
        let next = HorPatternRules.suggestion(weeks, pattern: HorPattern(period: 2, matches: 4, compared: 4),
                                              monday: at(16, 0), calendar: cal)
        XCTAssertEqual(next, [HorSlot(day: 0, startMinutes: 480, endMinutes: 720)])
    }

    func testNoPatternWithTooFewWeeks() {
        let weeks = HorPatternRules.weeks(shifts: [shift(2, 8, 12), shift(9, 8, 12)], before: at(16, 9), calendar: cal)
        XCTAssertNil(HorPatternRules.detect(weeks))
    }

    func testRotationSkipsFilledDayAndFollowsReanchoring() {
        let a = HorSlot(day: 0, startMinutes: 480, endMinutes: 720)
        let b = HorSlot(day: 1, startMinutes: 840, endMinutes: 1080)
        let rotation = HorRotation(anchor: at(16, 0), weeks: [[a], [b]])
        let items = HorRotationRules.generate(rotation, from: at(23, 0), count: 2, existing: [shift(24, 9, 10)],
                                              leaves: [], blocks: [], now: at(16, 8), calendar: cal)
        // Semaine du 23 = B mais le mardi 24 est déjà rempli ; semaine du 30 = A.
        XCTAssertEqual(items.map { $0.start }, [at(30, 8)])
        let moved = HorRotationRules.anchoring(rotation, week: 1, onMonday: at(16, 0), calendar: cal)
        XCTAssertEqual(HorRotationRules.weekIndex(moved, monday: at(23, 0), calendar: cal), 0)
    }

    func testDiffSeesMoveAndIgnoresNewWeek() {
        let old = shift(19, 18, 22)
        let previous = HorDiffRules.current(shifts: [old], now: at(16, 8), calendar: cal)
        let current = HorDiffRules.current(shifts: [shift(19, 14, 18), shift(25, 9, 12)], now: at(16, 9), calendar: cal)
        let changes = HorDiffRules.changes(previous: previous, current: current, now: at(16, 9), calendar: cal)
        XCTAssertEqual(changes.count, 1)
        guard case .moved(let from, let to)? = changes.first else { return XCTFail("déplacement attendu") }
        XCTAssertEqual(from.start, at(19, 18))
        XCTAssertEqual(to.start, at(19, 14))
    }

    func testWorkingDaysExcludeWeekendAndHoliday() {
        // Reçu lundi 9 novembre, créneau lundi 16 : mardi 10, jeudi 12, vendredi 13 (le 11 est férié).
        XCTAssertEqual(HorNoticeRules.workingDays(received: at(9, 10), shiftStart: at(16, 9), calendar: cal), 3)
        XCTAssertEqual(HorNoticeRules.workingDays(received: at(16, 8), shiftStart: at(16, 18), calendar: cal), 0)
    }

    func testEasterMonday2026IsHoliday() {
        XCTAssertTrue(HorNoticeRules.isHoliday(at(6, 12, month: 4), calendar: cal))
        XCTAssertFalse(HorNoticeRules.isHoliday(at(7, 12, month: 4), calendar: cal))
    }

    func testEndPredictionNeedsEightSamplesAndUsesMedian() {
        let deltas = [0, 10, 10, 15, 15, 20, 20, 60]
        let samples = deltas.map { HorEndSample(placeID: nil, weekday: 0, plannedMinutes: 240, deltaMinutes: $0) }
        XCTAssertEqual(HorEndRules.predict(samples)?.deltaMinutes, 15)
        XCTAssertNil(HorEndRules.predict(Array(samples.dropLast())))
    }

    func testHeavyWeekThresholds() {
        XCTAssertTrue(HorLoadRules.isHeavy(total: 1440, average: 1200, maximum: nil))
        XCTAssertFalse(HorLoadRules.isHeavy(total: 1439, average: 1200, maximum: nil))
        XCTAssertFalse(HorLoadRules.isHeavy(total: 1440, average: nil, maximum: nil))
        XCTAssertTrue(HorLoadRules.isHeavy(total: 601, average: nil, maximum: 600))
    }

    /// Un congé retire les heures du créneau prévu ce jour-là, le samedi comme le lundi. Sans créneau, aucun manque annoncé.
    func testShortfallRemovesTheRealHoursOfTheLeave() {
        var facts = AppFacts()
        facts.contracts = [ContractFact(start: at(1, 0, month: 9), weeklyHours: 13)]
        facts.shifts = [shift(20, 9, 13), shift(21, 9, 14)]
        func week() -> HorLowWeek? { return HorLowRules.weeks(facts: facts, blocks: [], from: at(16, 0), count: 1, calendar: cal).first }
        XCTAssertEqual(week()?.shortfallMinutes, 240)
        facts.leaves = [LeaveFact(startDay: at(21, 0), endDay: at(21, 0))]
        XCTAssertEqual(week()?.leaveMinutes, 300)
        XCTAssertEqual(week()?.plannedMinutes, 240)
        XCTAssertEqual(week()?.shortfallMinutes, 240)
        facts.leaves = [LeaveFact(startDay: at(16, 0), endDay: at(16, 0))]
        XCTAssertEqual(week()?.isLackExcused, true)
        XCTAssertEqual(week()?.shortfallMinutes, 0)
    }

    func testNoticeWeeksAreMondaysWithoutDuplicates() {
        let shifts: [ShiftFact] = [shift(24, 9, 12), shift(18, 9, 12), shift(16, 9, 12)]
        let weeks: [Date] = HorNoticeRules.weeks(shifts, calendar: cal)
        XCTAssertEqual(weeks, [at(16, 0), at(23, 0)])
        XCTAssertEqual(weeks.map { HorNoticeRules.weekKey($0, calendar: cal) }, ["2026-11-16", "2026-11-23"])
    }

    func testWeekdayBlockOutsideRangeBlocksNothing() {
        var block = HorBlock(startDay: at(17, 0), endDay: at(19, 0))
        block.weekdays = [0] // lundi, hors mardi à jeudi
        XCTAssertFalse(HorBlockedRules.blocksSomething(block, calendar: cal))
        block.weekdays = [2]
        XCTAssertTrue(HorBlockedRules.blocksSomething(block, calendar: cal))
    }

    func testBlockStaysCurrentUntilItsLastDay() {
        let block = HorBlock(startDay: at(16, 0), endDay: at(18, 0))
        XCTAssertTrue(HorBlockedRules.isCurrent(block, now: at(18, 22), calendar: cal))
        XCTAssertFalse(HorBlockedRules.isCurrent(block, now: at(19, 1), calendar: cal))
    }

    func testDraftForAPlannedShiftGivesItsHours() {
        let text = HorBlockedRules.draft(shift: shift(17, 14, 18), calendar: cal)
        XCTAssertTrue(text.contains("de 14:00 à 18:00"))
    }
}
