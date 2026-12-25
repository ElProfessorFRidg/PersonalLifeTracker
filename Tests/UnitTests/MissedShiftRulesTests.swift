import XCTest
@testable import PersonalLifeTracker

/// « Prévu à 10:00, je ne te vois pas. Tu y es ? »
final class MissedShiftRulesTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc

    private func shift(_ from: Date, _ to: Date, activity: ActivityType = .work) -> ShiftFact {
        return ShiftFact(start: from, end: to, activity: activity)
    }

    private func dates(_ shifts: [ShiftFact], sessions: [SessionFact] = [], leaves: [LeaveFact] = [], classes: Bool = true,
                       now: Date) -> [Date] {
        return MissedShiftRules.pending(shifts: shifts, sessions: sessions, leaves: leaves, tracksClasses: classes, now: now,
                                        calendar: calendar).map { $0.date }
    }

    func testAsksTwentyMinutesAfterEachPlannedStart() {
        let morning: ShiftFact = shift(nov16(8, 0), nov16(12, 0))
        let evening: ShiftFact = shift(nov16(14, 0), nov16(18, 0))
        XCTAssertEqual(dates([evening, morning], now: nov16(7, 0)), [nov16(8, 20), nov16(14, 20)])
        // Une date passée ne se rattrape pas.
        XCTAssertEqual(dates([evening, morning], now: nov16(9, 0)), [nov16(14, 20)])
        // Un créneau plus court que l'attente ne pose pas la question après sa fin.
        XCTAssertEqual(dates([shift(nov16(8, 0), nov16(8, 15))], now: nov16(7, 0)), [])
    }

    func testARunningOrMatchingSessionAnswersAlready() {
        let evening: ShiftFact = shift(nov16(14, 0), nov16(18, 0))
        let running: SessionFact = SessionFact(start: nov16(7, 58), end: nil)
        let morning: SessionFact = SessionFact(start: nov16(7, 58), end: nov16(12, 0))
        let early: SessionFact = SessionFact(start: nov16(13, 50), end: nov16(14, 5))
        XCTAssertEqual(dates([evening], sessions: [running], now: nov16(9, 0)), [])
        XCTAssertEqual(dates([evening], sessions: [morning], now: nov16(12, 1)), [nov16(14, 20)])
        XCTAssertEqual(dates([evening], sessions: [early], now: nov16(14, 6)), [])
        // Encore en cours quand le taf commence : la question reste.
        let lesson: SessionFact = SessionFact(activity: .education, start: nov16(8, 0), end: nil)
        XCTAssertEqual(dates([evening], sessions: [lesson], now: nov16(9, 0)), [nov16(14, 20)])
    }

    func testLeaveAndFollowUpShiftsStayQuiet() {
        let day: ShiftFact = shift(nov16(8, 0), nov16(12, 0))
        let next: ShiftFact = shift(nov16(12, 0), nov16(16, 0))
        let leave: LeaveFact = LeaveFact(startDay: nov16(0, 0), endDay: nov16(0, 0))
        XCTAssertEqual(dates([day, next], now: nov16(7, 0)), [nov16(8, 20)])
        XCTAssertEqual(dates([day], leaves: [leave], now: nov16(7, 0)), [])
    }

    func testClassesAskOncePerDayAndOnlyWithASchool() {
        let first: ShiftFact = shift(nov16(8, 0), nov16(9, 0), activity: .education)
        let second: ShiftFact = shift(nov16(10, 0), nov16(11, 0), activity: .education)
        XCTAssertEqual(dates([first, second], now: nov16(7, 0)), [nov16(8, 20)])
        XCTAssertEqual(dates([first, second], classes: false, now: nov16(7, 0)), [])
        XCTAssertEqual(MissedShiftRules.title(.education), "Tes cours ont commencé")
        XCTAssertEqual(MissedShiftRules.body(first, calendar: calendar), "Prévu à 08:00, je ne te vois pas. Tu y es ?")
    }

    func testDismissalIsReadBackAndExpires() {
        let id: String = PlannedWorkDismissals.id(shift: UUID(), start: nov16(8, 0), end: nov16(12, 0))
        let old: Data = PlannedWorkDismissals.adding("vieux", reason: "Non", to: Data(), now: nov16(8, 0).addingTimeInterval(-400 * 86_400)) ?? Data()
        let data: Data = PlannedWorkDismissals.adding(id, reason: "Non", to: old, now: nov16(8, 30)) ?? Data()
        XCTAssertEqual(Array(PlannedWorkDismissals.decode(data).keys), [id])
        XCTAssertEqual(PlannedWorkDismissals.decode(data)[id]?.reason, "Non")
    }

    /// Répondu il y a 40 jours : revoir cette semaine-là ne repose pas la question.
    func testDismissalLastsLongerThanAMonth() {
        let old: Data = PlannedWorkDismissals.adding("vieux", reason: "Non", to: Data(), now: nov16(8, 0).addingTimeInterval(-40 * 86_400)) ?? Data()
        let data: Data = PlannedWorkDismissals.adding("neuf", reason: "Non", to: old, now: nov16(8, 30)) ?? Data()
        XCTAssertEqual(Set(PlannedWorkDismissals.decode(data).keys), ["vieux", "neuf"])
    }

    /// Au taf il y a quelqu'un à prévenir, en cours non.
    func testOnlyWorkOffersToWarn() {
        let actions: [String: [String]] = Dictionary(uniqueKeysWithValues: MissedShiftReminder.notificationCategories.map { ($0.identifier, $0.actions.map { $0.identifier }) })
        XCTAssertEqual(actions[MissedShiftReminder.workCategory], [MissedShiftReminder.yesActionID, MissedShiftReminder.lateActionID, MissedShiftReminder.noActionID])
        XCTAssertEqual(actions[MissedShiftReminder.category], [MissedShiftReminder.yesActionID, MissedShiftReminder.noActionID])
    }
}
