import XCTest
@testable import PersonalLifeTracker

/// Saisie à la main : lendemain, heures rondes, créneau oublié, copie, pause proposée, arrêt oublié.
final class SessionEntryRulesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    // MARK: Lendemain et heures rondes

    func testEndEarlierThanStartIsTheNextDay() {
        XCTAssertTrue(SessionRules.endsNextDay(startTime: nov16(22, 0), endTime: nov16(6, 0), calendar: cal))
        XCTAssertFalse(SessionRules.endsNextDay(startTime: nov16(8, 0), endTime: nov16(12, 0), calendar: cal))
        XCTAssertFalse(SessionRules.endsNextDay(startTime: nov16(8, 0), endTime: nov17(8, 0), calendar: cal), "même heure : pas de session de 24 h")
    }

    func testRoundTimesOffersQuartersAndTheNearestHour() {
        XCTAssertEqual(SessionRules.roundTimes(around: nov16(17, 52, 40), calendar: cal), [nov16(17, 45), nov16(18, 0)])
        XCTAssertEqual(SessionRules.roundTimes(around: nov16(17, 20), calendar: cal), [nov16(17, 0), nov16(17, 15), nov16(17, 30)])
        XCTAssertEqual(SessionRules.roundTimes(around: nov16(17, 45), calendar: cal), [nov16(18, 0)])
        XCTAssertTrue(SessionRules.roundTimes(around: nov16(18, 0), calendar: cal).isEmpty)
    }

    func testRoundTimesCrossesMidnight() {
        XCTAssertEqual(SessionRules.roundTimes(around: nov16(23, 50), calendar: cal), [nov16(23, 45), nov17(0, 0)])
    }

    // MARK: Créneau oublié

    private func shift(_ start: Date, _ end: Date, _ activity: ActivityType = .work) -> ShiftFact {
        return ShiftFact(start: start, end: end, activity: activity)
    }

    func testForgottenShiftIsTheLatestFinishedOneWithoutSession() {
        let morning: ShiftFact = shift(nov16(8, 0), nov16(12, 0), .education)
        let evening: ShiftFact = shift(nov16(18, 0), nov16(21, 0))
        let all: [ShiftFact] = [morning, evening, shift(nov17(18, 0), nov17(21, 0))]
        XCTAssertEqual(SessionRules.forgottenShift(shifts: all, others: [], now: nov17(9, 0))?.start, nov16(18, 0))
        let logged: SessionInterval = SessionInterval(start: nov16(17, 56), end: nov16(21, 4))
        XCTAssertEqual(SessionRules.forgottenShift(shifts: all, others: [logged], now: nov17(9, 0))?.start, nov16(8, 0))
    }

    func testForgottenShiftIgnoresOldOnesAndLeave() {
        let evening: ShiftFact = shift(nov16(18, 0), nov16(21, 0))
        XCTAssertNil(SessionRules.forgottenShift(shifts: [evening], others: [], now: nov16(20, 0)), "pas encore fini")
        XCTAssertNil(SessionRules.forgottenShift(shifts: [evening], others: [], now: makeDate(cal, 2026, 11, 19, 9, 0)))
        let off: DateInterval = DateInterval(start: nov16(0, 0), end: nov17(0, 0))
        XCTAssertNil(SessionRules.forgottenShift(shifts: [evening], others: [], leaveDays: [off], now: nov17(9, 0)))
    }

    // MARK: Dupliquer

    func testCopyIsProposedTodayWhenItFits() {
        let slot: DateInterval? = SessionDuplication.suggestion(start: nov16(8, 0), end: nov16(12, 0), now: nov17(13, 0), others: [], calendar: cal)
        XCTAssertEqual(slot, DateInterval(start: nov17(8, 0), end: nov17(12, 0)))
    }

    func testCopyGoesBackToTheNearestFreeDay() {
        // Mardi 10 h : la copie de 8 h à 12 h serait dans le futur, et lundi est déjà pris par l'original.
        let original: SessionInterval = SessionInterval(start: nov16(8, 0), end: nov16(12, 0))
        let slot: DateInterval? = SessionDuplication.suggestion(start: nov16(8, 0), end: nov16(12, 0), now: nov17(10, 0),
                                                                others: [original], calendar: cal)
        XCTAssertEqual(slot, DateInterval(start: makeDate(cal, 2026, 11, 15, 8, 0), end: makeDate(cal, 2026, 11, 15, 12, 0)))
    }

    func testRunningSessionIsNotCopied() {
        XCTAssertNil(SessionDuplication.suggestion(start: nov16(8, 0), end: nil, now: nov16(9, 0), others: [], calendar: cal))
    }

    // MARK: Pause proposée

    func testSuggestedBreakIsRecentWhileRunningAndCenteredOnceFinished() {
        XCTAssertEqual(BreaksRules.suggestedBreak(sessionStart: nov16(8, 0), sessionEnd: nil, now: nov16(12, 0)),
                       DateInterval(start: nov16(11, 45), end: nov16(12, 0)))
        XCTAssertEqual(BreaksRules.suggestedBreak(sessionStart: nov16(8, 0), sessionEnd: nov16(16, 0), now: nov17(8, 0)),
                       DateInterval(start: nov16(11, 45), end: nov16(12, 15)))
    }

    func testSuggestedBreakStaysInsideAShortSession() {
        XCTAssertEqual(BreaksRules.suggestedBreak(sessionStart: nov16(8, 0), sessionEnd: nov16(8, 20), now: nov16(9, 0)),
                       DateInterval(start: nov16(8, 0), end: nov16(8, 20)))
        XCTAssertEqual(BreaksRules.suggestedBreak(sessionStart: nov16(8, 0), sessionEnd: nil, now: nov16(8, 5)),
                       DateInterval(start: nov16(8, 0), end: nov16(8, 5)))
        let short: DateInterval = BreaksRules.suggestedBreak(sessionStart: nov16(8, 0), sessionEnd: nov16(8, 40), now: nov16(9, 0))
        XCTAssertTrue(BreaksRules.isValidManualBreak(start: short.start, end: short.end, sessionStart: nov16(8, 0), sessionEnd: nov16(8, 40), now: nov16(9, 0)))
    }

    // MARK: Arrêt oublié

    func testOverdueEndOnlyOnceThePlannedEndIsPassed() {
        let shifts: [ShiftFact] = [shift(nov16(18, 0), nov16(21, 0))]
        XCTAssertNil(DaySummary.overdueEnd(start: nov16(17, 56), activity: .work, shifts: shifts, now: nov16(20, 59)))
        XCTAssertEqual(DaySummary.overdueEnd(start: nov16(17, 56), activity: .work, shifts: shifts, now: nov17(1, 0)), nov16(21, 0))
        XCTAssertNil(DaySummary.overdueEnd(start: nov16(17, 56), activity: .education, shifts: shifts, now: nov17(1, 0)))
    }

    /// Pleine hors pause, à moitié à dix minutes, vide à vingt et après.
    func testTheCupEmptiesInTwentyMinutes() {
        let start: Date = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(BreaksRules.cupLevel(start: nil, now: start), 1)
        XCTAssertEqual(BreaksRules.cupLevel(start: start, now: start.addingTimeInterval(600)), 0.5, accuracy: 0.001)
        XCTAssertEqual(BreaksRules.cupLevel(start: start, now: start.addingTimeInterval(4000)), 0)
        XCTAssertEqual(BreaksRules.cupLevel(start: start, now: start.addingTimeInterval(-60)), 1)
    }
}
