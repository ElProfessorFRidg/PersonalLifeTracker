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

    func testDoorIsBusyOnlyDuringTheBlockEvenPastMidnight() {
        var night = HorBlock(startDay: at(18, 0), endDay: at(18, 0))
        night.startMinute = 22 * 60
        night.endMinute = 6 * 60
        XCTAssertFalse(HorBlockedRules.isBlocked([night], at: at(18, 21), calendar: cal))
        XCTAssertTrue(HorBlockedRules.isBlocked([night], at: at(18, 22), calendar: cal))
        XCTAssertTrue(HorBlockedRules.isBlocked([night], at: at(19, 5), calendar: cal))
        XCTAssertFalse(HorBlockedRules.isBlocked([night], at: at(19, 6), calendar: cal))
        XCTAssertFalse(HorBlockedRules.isBlocked([], at: at(18, 22), calendar: cal))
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
        XCTAssertTrue(HorLoadRules.isLight(total: 360, average: 720))
        XCTAssertFalse(HorLoadRules.isLight(total: 660, average: 720))
        XCTAssertFalse(HorLoadRules.isLight(total: 360, average: nil))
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

    // MARK: Ordre des semaines

    private func rotation(_ order: [Int]?, types: Int = 3) -> HorRotation {
        let weeks: [[HorSlot]] = (0..<types).map { [HorSlot(day: $0, startMinutes: 480, endMinutes: 720)] }
        return HorRotation(anchor: at(16, 0), weeks: weeks, order: order)
    }

    /// Lettres de `count` semaines à partir du lundi 16 novembre décalé de `start` semaines.
    private func letters(_ rotation: HorRotation, from start: Int, count: Int) -> String {
        return (start..<start + count).compactMap { (offset: Int) -> String? in
            let monday: Date = PlanningRules.shiftWeek(at(16, 0), by: offset, calendar: cal)
            return HorRotationRules.weekIndex(rotation, monday: monday, calendar: cal).map { HorRotationRules.letter($0) }
        }.joined()
    }

    func testAnyOrderIsFollowedAlsoBeforeTheAnchor() {
        XCTAssertEqual(letters(rotation(nil, types: 2), from: 0, count: 4), "ABAB")
        XCTAssertEqual(letters(rotation([0, 1, 2]), from: -3, count: 6), "ABCABC")
        XCTAssertEqual(letters(rotation([2, 0, 1]), from: 0, count: 4), "CABC")
        XCTAssertEqual(letters(rotation([2, 0, 1]), from: -2, count: 2), "AB")
        XCTAssertEqual(letters(rotation([0, 1, 1, 0]), from: -4, count: 9), "ABBAABBAA")
        // Un indice sans semaine type est ignoré.
        XCTAssertEqual(letters(rotation([1, 7, 0], types: 2), from: 0, count: 3), "BAB")
    }

    func testDaylightSavingDoesNotShiftTheCycle() {
        let paris: Calendar = TestCalendar.paris
        let start: Date = makeDate(paris, 2026, 3, 23, 0, 0)
        let r = HorRotation(anchor: start, weeks: rotation(nil).weeks, order: [0, 1, 1, 0])
        let spring: [Int?] = (-2...3).map { HorRotationRules.weekIndex(r, monday: PlanningRules.shiftWeek(start, by: $0, calendar: paris), calendar: paris) }
        XCTAssertEqual(spring, [1, 0, 0, 1, 1, 0])
        let autumn: Date = makeDate(paris, 2026, 10, 26, 0, 0)
        XCTAssertEqual(HorRotationRules.weekPosition(r, monday: autumn, calendar: paris), 3)
    }

    func testCurrentWeekIsChosenByPosition() {
        let abba: HorRotation = rotation([0, 1, 1, 0], types: 2)
        let third: HorRotation = HorRotationRules.anchoring(abba, week: 2, onMonday: at(16, 0), calendar: cal)
        XCTAssertEqual(letters(third, from: 0, count: 4), "BAAB")
        XCTAssertEqual(WeekCycleRules.choice(1, in: [0, 1, 1, 0]), "B (2e sur 4)")
        XCTAssertEqual(WeekCycleRules.choice(0, in: [0, 1, 1, 0]), "A (1re sur 4)")
        XCTAssertEqual(WeekCycleRules.choice(1, in: [0, 1]), "B")
    }

    func testEditingTheOrderKeepsTheCurrentPosition() {
        let r: HorRotation = HorRotationRules.anchoring(rotation([0, 1, 1, 0], types: 2), week: 3, onMonday: at(16, 0), calendar: cal)
        let shorter = HorRotationRules.reordered(r, order: WeekCycleRules.removedLast(r.sequence), onMonday: at(16, 0), calendar: cal)
        XCTAssertEqual(HorRotationRules.weekPosition(shorter, monday: at(16, 0), calendar: cal), 2)
        let toggled = HorRotationRules.reordered(r, order: WeekCycleRules.toggled(r.sequence, at: 3, letters: 2), onMonday: at(16, 0), calendar: cal)
        XCTAssertEqual(letters(toggled, from: 0, count: 1), "B")
        XCTAssertEqual(WeekCycleRules.appended([0, 1], letters: 2), [0, 1, 0])
        XCTAssertEqual(WeekCycleRules.appended([0, 1, 2], letters: 4), [0, 1, 2, 0])
        XCTAssertEqual(WeekCycleRules.appended(Array(repeating: 0, count: 8), letters: 4).count, 8)
        XCTAssertEqual(WeekCycleRules.removedLast([0]), [0])
    }

    func testOneTypicalWeekIsNotShownAsALoneLetter() {
        XCTAssertEqual(WeekCycleRules.headline([0]), "Pareil chaque semaine")
        XCTAssertEqual(WeekCycleRules.headline([0, 1, 1, 0]), "A B B A")
        XCTAssertEqual(WeekCycleRules.weekTitle(0, of: 1), "Ta semaine")
        XCTAssertEqual(WeekCycleRules.weekTitle(1, of: 2), "Semaine B")
    }

    func testUpcomingWeeksCarryDateAndLetter() {
        let upcoming = HorRotationRules.upcoming(rotation([0, 1], types: 2), after: at(16, 0), count: 6, calendar: cal)
        XCTAssertEqual(upcoming.map { $0.index }, [1, 0, 1, 0, 1, 0])
        XCTAssertEqual(upcoming.last?.monday, at(28, 0, month: 12))
        XCTAssertEqual(WeekCycleRules.line(at(28, 0, month: 12), letter: 1, calendar: cal), "28 déc. : B")
    }

    // MARK: Ordre reconnu dans le planning

    /// Une lettre par semaine à partir du 5 octobre ; « . » : semaine sans créneau.
    private func history(_ text: String) -> [HorWeek] {
        return text.enumerated().map { (i: Int, letter: Character) -> HorWeek in
            let monday: Date = PlanningRules.shiftWeek(at(5, 0, month: 10), by: i, calendar: cal)
            var slots: [HorSlot] = []
            // Dix minutes d'écart d'une semaine à l'autre : la même semaine type.
            let drift: Int = i % 2 == 0 ? 0 : 10
            if letter == "x" { slots = [HorSlot(day: 0, startMinutes: 480 + drift, endMinutes: 720)] }
            if letter == "y" { slots = [HorSlot(day: 0, startMinutes: 840 + drift, endMinutes: 1200)] }
            if letter == "z" { slots = [HorSlot(day: 5, startMinutes: 600 + drift, endMinutes: 1080)] }
            return HorWeek(monday: monday, slots: slots)
        }
    }

    private func detected(_ text: String, leaves: [LeaveFact] = []) -> String? {
        return HorRotationRules.detect(history(text), leaves: leaves, calendar: cal).map { WeekCycleRules.text($0.sequence) }
    }

    func testDetectsTheShortestOrder() {
        XCTAssertEqual(detected("xyxy"), "A B")
        XCTAssertEqual(detected("xyzx"), "A B C")
        XCTAssertEqual(detected("xyyxx"), "A B B A")
        XCTAssertEqual(detected("zxyzxy"), "A B C")
        let abba = HorRotationRules.detect(history("yxxyyxxy"), calendar: cal)
        XCTAssertEqual(abba?.order, [0, 1, 1, 0])
        XCTAssertEqual(abba?.anchor, at(5, 0, month: 10))
        // La semaine type garde les heures de la plus récente.
        XCTAssertEqual(abba?.weeks.first?.first?.startMinutes, 850)
    }

    func testAHolidayInTheMiddleIsUnknownNotDifferent() {
        XCTAssertEqual(detected("xy.yxy"), "A B")
        // Congé le mercredi 4 novembre : la semaine, pourtant différente, ne compte pas.
        XCTAssertNil(detected("xyxyzy"))
        XCTAssertEqual(detected("xyxyzy", leaves: [LeaveFact(startDay: at(4, 0), endDay: at(4, 0))]), "A B")
    }

    func testNothingIsInvented() {
        XCTAssertNil(detected("xy"))
        XCTAssertNil(detected("xyz"))
        XCTAssertNil(detected("xyxzyy"))
        XCTAssertNil(detected("x.."))
        XCTAssertNil(detected(""))
    }

    func testRotationSavedBeforeOrdersStillLoads() throws {
        let old = Data("{\"anchor\":0,\"weeks\":[[{\"day\":0,\"startMinutes\":480,\"endMinutes\":720,\"activity\":\"work\"}],[]]}".utf8)
        let r = try JSONDecoder().decode(HorRotation.self, from: old)
        XCTAssertNil(r.order)
        XCTAssertEqual(r.sequence, [0, 1])
    }

    func testSameHoursAreWrittenOnce() {
        let evening: [HorSlot] = [1, 2, 5].map { HorSlot(day: $0, startMinutes: 1080, endMinutes: 1260) }
        XCTAssertEqual(HorPatternRules.describe(evening + [HorSlot(day: 6, startMinutes: 1200, endMinutes: 1500)]),
                       "Mardi, mercredi et samedi 18:00 à 21:00\nDimanche 20:00 à 01:00")
        XCTAssertEqual(HorPatternRules.describe(HorSlot(day: 0, startMinutes: 540, endMinutes: 780)), "Lundi 09:00 à 13:00")
    }

    func testChangeTrackSaysWhatMoved() {
        let calendar: Calendar = cal
        func slot(_ day: Int, _ hour: Int, _ length: Int) -> HorSnapSlot {
            let start: Date = makeDate(calendar, 2026, 12, day, hour, 0)
            return HorSnapSlot(id: UUID(), start: start, end: start.addingTimeInterval(Double(length) * 3_600), activity: "work")
        }
        func words(_ change: HorChange) -> String { return HorChangeTrack(change, calendar: calendar).summary }
        XCTAssertEqual(words(.moved(from: slot(28, 14, 4), to: slot(28, 13, 4))), "1 h plus tôt")
        XCTAssertEqual(words(.moved(from: slot(28, 14, 4), to: slot(28, 14, 6))), "2 h de plus")
        XCTAssertEqual(words(.moved(from: slot(28, 14, 4), to: slot(28, 15, 3))), "1 h de moins")
        XCTAssertEqual(words(.moved(from: slot(28, 14, 4), to: slot(28, 9, 6))), "Autres heures")
        XCTAssertEqual(words(.added(slot(28, 14, 4))), "En plus")
        let night: HorChangeTrack = HorChangeTrack(.removed(slot(28, 22, 7)), calendar: calendar)
        XCTAssertEqual(night.before, 1320..<1740)
        XCTAssertNil(night.after)
        XCTAssertEqual(night.share(night.axis.lowerBound), 0, accuracy: 0.001)
        XCTAssertEqual(night.share(night.axis.upperBound), 1, accuracy: 0.001)
    }

    func testKeepingOneChangeLeavesTheOthers() {
        let calendar: Calendar = cal
        let now: Date = makeDate(calendar, 2026, 12, 28, 8, 0)
        func shift(_ day: Int, _ hour: Int) -> ShiftFact {
            return ShiftFact(start: makeDate(calendar, 2026, 12, day, hour, 0), end: makeDate(calendar, 2026, 12, day, hour + 4, 0))
        }
        let old: HorSnapshot = HorDiffRules.current(shifts: [shift(29, 9), shift(30, 9)], now: now, calendar: calendar)
        let new: HorSnapshot = HorDiffRules.current(shifts: [shift(29, 10), shift(30, 11)], now: now, calendar: calendar)
        let changes: [HorChange] = HorDiffRules.changes(previous: old, current: new, now: now, calendar: calendar)
        XCTAssertEqual(changes.count, 2)
        let kept: HorSnapshot = HorDiffRules.accepting(changes[0], in: old)
        XCTAssertEqual(HorDiffRules.changes(previous: kept, current: new, now: now, calendar: calendar), [changes[1]])
    }

    /// Anciens plannings s'ouvre sur le dernier mois rempli, pas sur un début de mois vide.
    func testArchiveOpensOnTheLastFilledMonth() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 5, 12, 0)
        let monday: Date = makeDate(cal, 2027, 1, 4, 0, 0)
        func last(_ days: [Date]) -> Int? {
            var facts: AppFacts = AppFacts()
            facts.shifts = days.map { ShiftFact(start: $0, end: $0.addingTimeInterval(3600)) }
            return HorArchiveRules.lastMonth(facts: facts, before: monday, now: now, calendar: cal)
        }
        XCTAssertNil(last([]))
        XCTAssertNil(last([makeDate(cal, 2027, 1, 6, 9, 0)]), "Un créneau à venir n'est pas un ancien planning")
        XCTAssertEqual(last([makeDate(cal, 2027, 1, 2, 9, 0)]), 0)
        XCTAssertEqual(last([makeDate(cal, 2026, 12, 19, 9, 0), makeDate(cal, 2027, 1, 6, 9, 0)]), -1)
        XCTAssertEqual(last([makeDate(cal, 2025, 11, 3, 9, 0)]), -14)
        var worked: AppFacts = AppFacts()
        worked.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2026, 10, 3, 9, 0), end: makeDate(cal, 2026, 10, 3, 12, 0), placeID: nil)]
        XCTAssertEqual(HorArchiveRules.lastMonth(facts: worked, before: monday, now: now, calendar: cal), -3)
    }
}
