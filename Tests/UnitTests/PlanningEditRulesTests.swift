import XCTest
@testable import PersonalLifeTracker

/// Semaine du lundi 16 novembre 2026 (UTC). Attendus calculés à la main.
final class PlanningEditRulesTests: XCTestCase {
    private let utc: Calendar = TestCalendar.utc
    private let paris: Calendar = TestCalendar.paris
    private var monday: Date { return nov16(0, 0) }

    private func day(_ number: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        return makeDate(utc, 2026, 11, number, hour, minute)
    }

    private func slot(_ start: Date, _ end: Date, _ activity: ActivityType = .work) -> PlanSlot {
        return PlanSlot(id: UUID(), start: start, end: end, activity: activity)
    }

    private func busy(_ start: Date, _ end: Date, _ activity: ActivityType = .work) -> PlanningBusy {
        return PlanningBusy(shiftID: UUID(), start: start, end: end, activity: activity, title: activity.title)
    }

    // MARK: Déplacer un jour

    /// Mardi 17, 9:00 à 12:00 et 18:00 à 2:00, posés jeudi 19 : mêmes heures, la nuit finit le lendemain. Le cours reste mardi.
    func testADayMovesWithItsHours() {
        let morning: PlanSlot = slot(day(17, 9), day(17, 12))
        let night: PlanSlot = slot(day(17, 18), day(18, 2))
        let lesson: PlanSlot = slot(day(17, 14), day(17, 16), .education)
        let moved: [PlanSlot]? = PlanningEditRules.moved([morning, night, lesson], from: day(17), to: day(19), now: day(16, 12), calendar: utc)
        XCTAssertEqual(moved, [PlanSlot(id: morning.id, start: day(19, 9), end: day(19, 12), activity: .work),
                               PlanSlot(id: night.id, start: day(19, 18), end: day(20, 2), activity: .work)])
    }

    func testADayStaysWhenItCannotMove() {
        let morning: PlanSlot = slot(day(17, 9), day(17, 12))
        let taken: PlanSlot = slot(day(19, 11), day(19, 15))
        func moved(_ target: Date, now: Date) -> [PlanSlot]? {
            return PlanningEditRules.moved([morning, taken], from: day(17), to: target, now: now, calendar: utc)
        }
        XCTAssertNil(moved(day(19), now: day(16)), "le jeudi est déjà pris à 11 h")
        XCTAssertNil(moved(day(17, 20), now: day(16)), "même jour")
        XCTAssertNil(moved(day(15), now: day(16)), "jour passé")
        XCTAssertNil(moved(day(20), now: day(17, 10)), "déjà commencé")
        XCTAssertEqual(moved(day(20), now: day(16))?.first?.start, day(20, 9))
    }

    /// Le 25 octobre 2026, l'heure change à Paris : 9 h reste 9 h.
    func testAMoveKeepsTheClockAcrossTheTimeChange() {
        let morning: PlanSlot = slot(makeDate(paris, 2026, 10, 24, 9, 0), makeDate(paris, 2026, 10, 24, 13, 0))
        let moved: PlanSlot? = PlanningEditRules.moved([morning], from: morning.start, to: makeDate(paris, 2026, 10, 26, 0, 0),
                                                       now: makeDate(paris, 2026, 10, 20, 0, 0), calendar: paris)?.first
        XCTAssertEqual(moved?.start, makeDate(paris, 2026, 10, 26, 9, 0))
        XCTAssertEqual(moved?.end, makeDate(paris, 2026, 10, 26, 13, 0))
    }

    // MARK: Heures

    func testEndStaysOnTheSameDayWhenLater() {
        XCTAssertEqual(PlanningEditRules.end(start: day(16, 9), time: day(16, 17, 30), calendar: utc), day(16, 17, 30))
        // Le jour porté par l'heure choisie ne compte pas.
        XCTAssertEqual(PlanningEditRules.end(start: day(16, 9), time: day(20, 17, 30), calendar: utc), day(16, 17, 30))
    }

    func testEndRollsToTheNextDayForANightShift() {
        XCTAssertEqual(PlanningEditRules.end(start: day(16, 22), time: day(16, 6), calendar: utc), day(17, 6))
        XCTAssertEqual(PlanningEditRules.end(start: day(16, 22), time: day(16, 22), calendar: utc), day(17, 22))
        XCTAssertEqual(PlanningEditRules.end(start: day(16, 18), time: day(16, 0), calendar: utc), day(17, 0))
    }

    func testEndOnTheClockChangeNightKeepsTheShownHour() {
        // Nuit du 24 au 25 octobre 2026 à Paris : 22:00 à 06:00 affichés, 9 h réelles.
        let start: Date = makeDate(paris, 2026, 10, 24, 22, 0)
        let end: Date = PlanningEditRules.end(start: start, time: makeDate(paris, 2026, 10, 24, 6, 0), calendar: paris)
        XCTAssertEqual(end, makeDate(paris, 2026, 10, 25, 6, 0))
        XCTAssertEqual(end.timeIntervalSince(start), 9 * 3600)
    }

    func testSuggestedHoursWithoutHistory() {
        XCTAssertEqual(PlanningEditRules.suggestedHours(day: day(18, 15), slots: [], calendar: utc),
                       DateInterval(start: day(18, 9), end: day(18, 13)))
    }

    func testSuggestedHoursFollowTheSameWeekdayThenTheLastShift() {
        let monday: PlanSlot = slot(day(9, 14), day(9, 18))
        let saturday: PlanSlot = slot(day(14, 10), day(14, 19))
        let lesson: PlanSlot = slot(day(15, 8), day(15, 9), .education)
        let all: [PlanSlot] = [saturday, lesson, monday]
        XCTAssertEqual(PlanningEditRules.suggestedHours(day: day(16), slots: all, calendar: utc),
                       DateInterval(start: day(16, 14), end: day(16, 18)))
        XCTAssertEqual(PlanningEditRules.suggestedHours(day: day(18), slots: all, calendar: utc),
                       DateInterval(start: day(18, 10), end: day(18, 19)))
    }

    func testSuggestedHoursOnATakenDayStartAfterTheLastSlot() {
        let previous: PlanSlot = slot(day(9, 9), day(9, 12))
        let morning: PlanSlot = slot(day(16, 9), day(16, 13))
        XCTAssertEqual(PlanningEditRules.suggestedHours(day: day(16), slots: [previous, morning], calendar: utc),
                       DateInterval(start: day(16, 13), end: day(16, 16)))
    }

    func testSuggestedHoursBeforeANightShift() {
        let previous: PlanSlot = slot(day(9, 21), day(10, 1))
        let night: PlanSlot = slot(day(16, 22), day(17, 6))
        XCTAssertEqual(PlanningEditRules.suggestedHours(day: day(16), slots: [previous, night], calendar: utc),
                       DateInterval(start: day(16, 18), end: day(16, 22)))
    }

    // MARK: Copie

    func testCopyAddsEverythingToAnEmptyWeekAndNothingTheSecondTime() {
        let a: PlanSlot = slot(day(16, 9), day(16, 13))
        let b: PlanSlot = slot(day(20, 22), day(21, 2))
        let plan: PlanningCopyPlan = PlanningEditRules.copyPlan(slots: [a, b], from: monday, to: [day(23)], calendar: utc)
        XCTAssertEqual(plan.items, [PlanningCopyItem(sourceID: a.id, start: day(23, 9), end: day(23, 13)),
                                    PlanningCopyItem(sourceID: b.id, start: day(27, 22), end: day(28, 2))])
        XCTAssertEqual(plan.skipped, 0)
        let already: [PlanSlot] = plan.items.map { slot($0.start, $0.end) }
        let again: PlanningCopyPlan = PlanningEditRules.copyPlan(slots: [a, b] + already, from: monday, to: [day(23)], calendar: utc)
        XCTAssertTrue(again.items.isEmpty)
        XCTAssertEqual(again.skipped, 2)
    }

    func testCopyKeepsAClassAtTheSameTimeAndSkipsOnlyTheSameActivity() {
        let work: PlanSlot = slot(day(16, 9), day(16, 13))
        let lesson: PlanSlot = slot(day(23, 10), day(23, 12), .education)
        let plan: PlanningCopyPlan = PlanningEditRules.copyPlan(slots: [work, lesson], from: monday, to: [day(23)], calendar: utc)
        XCTAssertEqual(plan.items.count, 1)
        XCTAssertEqual(plan.skipped, 0)
    }

    func testCopyOverSeveralWeeksNeverTouchesTheSource() {
        let work: PlanSlot = slot(day(16, 9), day(16, 13))
        let plan: PlanningCopyPlan = PlanningEditRules.copyPlan(slots: [work], from: monday, to: [monday, day(23), day(30)], calendar: utc)
        XCTAssertEqual(plan.items.map { $0.start }, [day(23, 9), day(30, 9)])
        XCTAssertEqual(plan.skipped, 0)
    }

    func testLastFilledWeekSkipsEmptyWeeks() {
        let old: PlanSlot = slot(day(4, 9), day(4, 13))
        let later: PlanSlot = slot(day(24, 9), day(24, 13))
        XCTAssertEqual(PlanningEditRules.lastFilledWeek(before: monday, slots: [later, old], calendar: utc), day(2))
        XCTAssertNil(PlanningEditRules.lastFilledWeek(before: day(2), slots: [later, old], calendar: utc))
    }

    // MARK: Prévu contre réel

    func testElapsedMinutesCountTheRunningShiftUpToNow() {
        let week: DateInterval = DateInterval(start: monday, end: day(23))
        let list: [PlanningBusy] = [busy(day(16, 9), day(16, 13)), busy(day(17, 14), day(17, 18)), busy(day(18, 9), day(18, 13)),
                                    busy(day(16, 14), day(16, 16), .education)]
        XCTAssertEqual(PlanningEditRules.elapsedMinutes(.work, busy: list, week: week, now: day(17, 15, 30)), 330)
        XCTAssertEqual(PlanningEditRules.elapsedMinutes(.work, busy: list, week: week, now: day(16, 8)), 0)
        XCTAssertEqual(PlanningEditRules.elapsedMinutes(.education, busy: list, week: week, now: day(20)), 120)
    }

    func testMatchGivesTheGapWithThePlannedShift() {
        let planned: PlanningBusy = busy(day(16, 9), day(16, 13))
        let session: SessionFact = SessionFact(start: day(16, 8, 55), end: day(16, 13, 15))
        XCTAssertEqual(PlanningEditRules.match(session: session, minutes: 260, sessions: [session], busy: [planned]),
                       PlannedMatch(shiftID: planned.shiftID, start: planned.start, end: planned.end, differenceMinutes: 20))
    }

    func testNoMatchWhenSharedRunningOrWithoutPlan() {
        let planned: PlanningBusy = busy(day(16, 9), day(16, 17))
        let morning: SessionFact = SessionFact(start: day(16, 9), end: day(16, 12))
        let afternoon: SessionFact = SessionFact(start: day(16, 13), end: day(16, 17))
        XCTAssertNil(PlanningEditRules.match(session: morning, minutes: 180, sessions: [morning, afternoon], busy: [planned]))
        XCTAssertNil(PlanningEditRules.match(session: morning, minutes: 180, sessions: [morning], busy: []))
        let running: SessionFact = SessionFact(start: day(16, 9), end: nil)
        XCTAssertNil(PlanningEditRules.match(session: running, minutes: 60, sessions: [running], busy: [planned]))
        // Une session sur deux créneaux : l'écart se lit sur la journée.
        let whole: SessionFact = SessionFact(start: day(16, 9), end: day(16, 20))
        XCTAssertNil(PlanningEditRules.match(session: whole, minutes: 660, sessions: [whole], busy: [planned, busy(day(16, 18), day(16, 20))]))
    }

    func testMissedOnlyWhenOverWithoutAnySession() {
        let planned: PlanningBusy = busy(day(16, 9), day(16, 13))
        let session: SessionFact = SessionFact(start: day(16, 9, 30), end: day(16, 12))
        XCTAssertTrue(PlanningEditRules.isMissed(planned, sessions: [], now: day(16, 13)))
        XCTAssertFalse(PlanningEditRules.isMissed(planned, sessions: [], now: day(16, 12)))
        XCTAssertFalse(PlanningEditRules.isMissed(planned, sessions: [session], now: day(17)))
    }
}
