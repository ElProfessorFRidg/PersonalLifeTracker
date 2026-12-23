import XCTest
@testable import PersonalLifeTracker

/// Ce qui suit une session hors de l'app : widgets, notifications, Siri.
final class SessionSyncRulesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    // MARK: Widgets

    func testWidgetIgnoresSessionsNotConfirmed() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: nov16(8, 0), end: nov16(12, 0), isConfirmed: false),
                          SessionFact(activity: .work, start: nov16(14, 0), end: nov16(16, 0))]
        let s: WidgetSnapshot = WidgetSnapshotBuilder.build(facts: facts, moduleEnabled: true, showPlace: true, now: nov16(19, 0), calendar: cal)
        XCTAssertEqual(s.todayMinutes(.work, now: nov16(19, 0), calendar: cal), 120)
    }

    func testWidgetRemovesTheUnpaidBreakOfTheRunningSession() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: nov16(8, 0), end: nil,
                                      unpaid: [BreakInterval(start: nov16(10, 0), end: nov16(10, 30))])]
        let s: WidgetSnapshot = WidgetSnapshotBuilder.build(facts: facts, moduleEnabled: true, showPlace: true, now: nov16(12, 0), calendar: cal)
        XCTAssertEqual(s.todayMinutes(.work, now: nov16(12, 0), calendar: cal), 210, "4 h moins 30 min")
        XCTAssertEqual(s.weekMinutes(.work, now: nov16(12, 0)), 210)
    }

    // MARK: Notifications

    func testDoubtfulHourWritesBothHoursOnItsButtons() {
        XCTAssertEqual(DetectionNotificationRules.category(for: nov16(17, 30), asksHour: true, calendar: cal), "plt.detection.doubt.17")
        XCTAssertEqual(DetectionNotificationRules.category(for: nov16(17, 56), asksHour: true, calendar: cal), DetectionNotificationRules.confirmCategory)
        XCTAssertEqual(DetectionNotificationRules.category(for: nov16(17, 30), asksHour: false, calendar: cal), DetectionNotificationRules.confirmCategory)
        XCTAssertEqual(DetectionNotificationRules.hourTitles(hour: 8).before, "Compter 08:00")
        XCTAssertEqual(DetectionNotificationRules.hourTitles(hour: 8).after, "Compter 09:00")
        XCTAssertEqual(DetectionNotificationRules.hourTitles(hour: 23).after, "Compter 00:00")
    }

    func testChosenHourFollowsTheButton() {
        let before: String = DetectionNotificationRules.hourBeforeActionID
        let after: String = DetectionNotificationRules.hourAfterActionID
        XCTAssertEqual(DetectionNotificationRules.chosenHour(actionID: before, bound: nov16(23, 30), calendar: cal), nov16(23, 0))
        XCTAssertEqual(DetectionNotificationRules.chosenHour(actionID: after, bound: nov16(23, 30), calendar: cal), nov17(0, 0))
        XCTAssertNil(DetectionNotificationRules.chosenHour(actionID: "autre", bound: nov16(23, 30), calendar: cal))
        XCTAssertNil(DetectionNotificationRules.chosenHour(actionID: before, bound: nov16(23, 5), calendar: cal), "heure corrigée entre-temps")
    }

    func testExactBaseAsksForAYesInsteadOfAnHour() {
        let t: DetectionNotificationText = DetectionNotificationRules.text(kind: .arrival, placeName: "Taf", placeType: .taf,
                                                                           bound: nov16(17, 30), asksHour: false, calendar: cal)
        XCTAssertEqual(t.body, "T'es arrivé au taf à 17:30, c'est bon ?")
    }

    // MARK: Siri

    func testTodaySaysWhatStillWaits() {
        XCTAssertEqual(IntentDialogs.today(workSeconds: 0, studySeconds: 0, isRunning: false, waiting: 1),
                       "Pas encore d'heure comptée aujourd'hui. Une session à confirmer.")
        XCTAssertEqual(IntentDialogs.today(workSeconds: 3600, studySeconds: 0, isRunning: false, waiting: 2),
                       "Aujourd'hui : Taf 1 h 00. 2 sessions à confirmer.")
    }
}
