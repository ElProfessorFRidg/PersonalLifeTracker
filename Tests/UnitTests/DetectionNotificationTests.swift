import XCTest
@testable import PersonalLifeTracker

final class DetectionNotificationTests: XCTestCase {
    private let utc = TestCalendar.utc

    func testArrivalTextOutsideDoubtZone() {
        let t = DetectionNotificationRules.text(kind: .arrival, placeName: "Taf", placeType: .taf,
                                                bound: nov16(17, 56), calendar: utc)
        XCTAssertEqual(t.body, "T'es arrivé au taf à 17:56, c'est bon ?")
        XCTAssertEqual(t.title, "Arrivée détectée")
    }

    func testDepartureTextOutsideDoubtZone() {
        let t = DetectionNotificationRules.text(kind: .departure, placeName: "Supérette du Canal", placeType: .taf,
                                                bound: nov16(22, 3), calendar: utc)
        XCTAssertEqual(t.body, "T'es parti du taf (Supérette du Canal) à 22:03, c'est bon ?")
    }

    func testCoursesAndCoursPhrases() {
        XCTAssertEqual(DetectionNotificationRules.placePhraseAt(name: "Lycée Pasteur", type: .cours), "en cours (Lycée Pasteur)")
        XCTAssertEqual(DetectionNotificationRules.placePhraseFrom(name: "Lycée Pasteur", type: .cours), "du cours (Lycée Pasteur)")
        XCTAssertEqual(DetectionNotificationRules.placePhraseAt(name: "Carrefour", type: .courses), "à Carrefour")
        XCTAssertEqual(DetectionNotificationRules.placePhraseFrom(name: "Carrefour", type: .courses), "de Carrefour")
    }

    func testDoubtZoneBoundaries() {
        XCTAssertFalse(DetectionNotificationRules.isInDoubtZone(nov16(6, 14), calendar: utc))
        XCTAssertTrue(DetectionNotificationRules.isInDoubtZone(nov16(6, 15), calendar: utc))
        XCTAssertTrue(DetectionNotificationRules.isInDoubtZone(nov16(6, 45), calendar: utc))
        XCTAssertFalse(DetectionNotificationRules.isInDoubtZone(nov16(6, 46), calendar: utc))
        XCTAssertFalse(DetectionNotificationRules.isInDoubtZone(nov16(7, 0), calendar: utc))
    }

    func testDoubtTextAsksToChooseHour() {
        let a = DetectionNotificationRules.text(kind: .arrival, placeName: "Taf", placeType: .taf,
                                                bound: nov16(17, 30), calendar: utc)
        XCTAssertEqual(a.body, "Ton arrivée au taf est vers 17:30. Tu choisis l'heure ?")
        let d = DetectionNotificationRules.text(kind: .departure, placeName: "Taf", placeType: .taf,
                                                bound: nov16(22, 15), calendar: utc)
        XCTAssertEqual(d.body, "Ton départ du taf est vers 22:15. Tu choisis l'heure ?")
    }

    func testTextUsesCalendarTimeZone() {
        // 17:56 UTC est 18:56 à Paris en novembre (UTC+1).
        let t = DetectionNotificationRules.text(kind: .arrival, placeName: "Taf", placeType: .taf,
                                                bound: nov16(17, 56), calendar: TestCalendar.paris)
        XCTAssertEqual(t.body, "T'es arrivé au taf à 18:56, c'est bon ?")
    }

    func testNoEmDashInTexts() {
        let t = DetectionNotificationRules.text(kind: .departure, placeName: "Lycée", placeType: .cours,
                                                bound: nov16(16, 50), calendar: utc)
        XCTAssertFalse(t.body.contains("\u{2014}"))
        XCTAssertFalse(t.title.contains("\u{2014}"))
    }

    func testQuietHoursBoundaries() {
        XCTAssertTrue(DetectionNotificationRules.isQuietHour(nov16(4, 59), calendar: utc))
        XCTAssertFalse(DetectionNotificationRules.isQuietHour(nov16(5, 0), calendar: utc))
        XCTAssertFalse(DetectionNotificationRules.isQuietHour(nov16(21, 59), calendar: utc))
        XCTAssertTrue(DetectionNotificationRules.isQuietHour(nov16(22, 0), calendar: utc))
        XCTAssertTrue(DetectionNotificationRules.isQuietHour(nov16(0, 0), calendar: utc))
    }

    func testVerdictQuietHours() {
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(23, 30), sentDates: [], calendar: utc), .quietHours)
    }

    func testVerdictDailyLimit() {
        var sent: [Date] = []
        for h in 6..<11 { sent.append(nov16(h, 0)) }          // 5 envoyées
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(12, 0), sentDates: sent, calendar: utc), .send)
        sent.append(nov16(11, 0))                              // 6 envoyées
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(12, 0), sentDates: sent, calendar: utc), .dailyLimitReached)
    }

    func testDailyLimitCountsOnlyTheSameDay() {
        var sent: [Date] = []
        for h in 6..<12 { sent.append(nov16(h, 0)) }           // 6 la veille
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov17(8, 0), sentDates: sent, calendar: utc), .send)
    }

    func testDayBoundaryUsesCalendarTimeZone() {
        let now: Date = makeDate(TestCalendar.paris, 2026, 11, 17, 9, 0)
        // 22:30 UTC le 16 est 23:30 à Paris le 16 : jour précédent pour l'utilisateur, la limite ne s'applique pas.
        var before: [Date] = []
        for m in 30..<36 { before.append(nov16(22, m)) }
        XCTAssertEqual(DetectionNotificationRules.verdict(now: now, sentDates: before, calendar: TestCalendar.paris), .send)
        // 23:30 UTC le 16 est 00:30 à Paris le 17 : même jour que `now`, la limite s'applique.
        var same: [Date] = []
        for m in 30..<36 { same.append(nov16(23, m)) }
        XCTAssertEqual(DetectionNotificationRules.verdict(now: now, sentDates: same, calendar: TestCalendar.paris), .dailyLimitReached)
        XCTAssertEqual(DetectionNotificationRules.maxPerDay, 6)
    }

    func testPendingCorrectionStoreRoundTrip() {
        let isolated = makeIsolatedDefaults()
        defer { isolated.defaults.removePersistentDomain(forName: isolated.name) }
        let store = PendingCorrectionStore(defaults: isolated.defaults)
        XCTAssertNil(store.sessionUID)
        let uid = UUID()
        store.set(uid)
        XCTAssertEqual(store.sessionUID, uid)
        store.clear()
        XCTAssertNil(store.sessionUID)
    }

    // MARK: Réglages (section 123)

    func testCustomQuietHoursMaximumAndMutedTypeAreRead() {
        var prefs = NotificationPreferences()
        prefs.quietStartHour = 20
        prefs.quietEndHour = 8
        prefs.maxPerDay = 1
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(20, 0), sentDates: [], calendar: utc, preferences: prefs), .quietHours)
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(7, 59), sentDates: [], calendar: utc, preferences: prefs), .quietHours)
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(8, 0), sentDates: [], calendar: utc, preferences: prefs), .send)
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(10, 0), sentDates: [nov16(9, 0)], calendar: utc, preferences: prefs), .dailyLimitReached)
        prefs.setMuted("arrival", true)
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(10, 0), sentDates: [], calendar: utc, preferences: prefs, kind: .arrival), .mutedType)
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(10, 0), sentDates: [], calendar: utc, preferences: prefs, kind: .departure), .send)
    }

    func testQuietHoursInsideOneDayAndSwitchedOff() {
        var prefs = NotificationPreferences()
        prefs.quietStartHour = 13
        prefs.quietEndHour = 15
        XCTAssertFalse(DetectionNotificationRules.isQuietHour(nov16(12, 59), calendar: utc, preferences: prefs))
        XCTAssertTrue(DetectionNotificationRules.isQuietHour(nov16(13, 0), calendar: utc, preferences: prefs))
        XCTAssertFalse(DetectionNotificationRules.isQuietHour(nov16(15, 0), calendar: utc, preferences: prefs))
        prefs.quietHoursOn = false
        XCTAssertFalse(DetectionNotificationRules.isQuietHour(nov16(14, 0), calendar: utc, preferences: prefs))
    }

    func testVacationSilencesDetection() {
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(12, 0), sentDates: [], calendar: utc, isOnVacation: true), .vacation)
    }

    private func traces(_ type: String, answeredLast: Bool = false) -> [NotificationTrace] {
        // Cinq rappels, du 11 au 15 novembre à 09:00.
        return (11...15).map { (day: Int) -> NotificationTrace in
            NotificationTrace(id: "\(type)-\(day)", type: type, date: makeDate(TestCalendar.utc, 2026, 11, day, 9, 0),
                              answered: answeredLast && day == 15)
        }
    }

    func testFiveUnansweredRemindersLeadToAProposal() {
        let now = nov16(9, 0)
        XCTAssertEqual(NotificationLearning.proposal(traces: traces("morning_brief"), muted: [], lastAnswers: [:], now: now), "morning_brief")
        // Le dernier a moins de 24 h : trop tôt pour dire qu'il est ignoré.
        XCTAssertNil(NotificationLearning.proposal(traces: traces("morning_brief"), muted: [], lastAnswers: [:], now: nov16(8, 59)))
        XCTAssertNil(NotificationLearning.proposal(traces: traces("morning_brief", answeredLast: true), muted: [], lastAnswers: [:], now: now))
        XCTAssertNil(NotificationLearning.proposal(traces: traces("morning_brief"), muted: ["morning_brief"], lastAnswers: [:], now: now))
        XCTAssertNil(NotificationLearning.proposal(traces: traces("arrival"), muted: [], lastAnswers: [:], now: now), "essentielle, protégée")
    }

    func testProposalWaitsAMonthAfterAnAnswer() {
        let list = traces("morning_brief")
        let answered = nov16(9, 0)
        XCTAssertNil(NotificationLearning.proposal(traces: list, muted: [], lastAnswers: ["morning_brief": answered],
                                                   now: makeDate(TestCalendar.utc, 2026, 12, 15, 9, 0)))
        XCTAssertEqual(NotificationLearning.proposal(traces: list, muted: [], lastAnswers: ["morning_brief": answered],
                                                     now: makeDate(TestCalendar.utc, 2026, 12, 16, 9, 0)), "morning_brief")
    }

    func testCoordinatorRemovesOnlyWhatTheUserRefuses() {
        var prefs = NotificationPreferences()
        prefs.maxPerDay = 2
        prefs.mutedTypes = ["badge_reminder"]
        let pending = [
            PendingReminder(id: "plt.module.badge_reminder.a", date: nov16(9, 0)),
            PendingReminder(id: "plt.module.notes.a", date: nov16(10, 0)),
            PendingReminder(id: "plt.module.notes.b", date: nov16(11, 0)),
            PendingReminder(id: "plt.module.notes.c", date: nov16(12, 0)),
            PendingReminder(id: "plt.module.focus.fin", date: nov16(23, 0)),
            PendingReminder(id: "plt.module.notes.d", date: nov17(22, 30)),
            PendingReminder(id: "autre.rappel", date: nov16(23, 0))
        ]
        XCTAssertEqual(NotificationCoordinator.toRemove(pending, preferences: prefs, pause: nil, calendar: utc),
                       ["plt.module.badge_reminder.a", "plt.module.notes.c", "plt.module.notes.d"])
        let pause = VacationPause(start: nov16(0, 0), end: nov17(0, 0))
        XCTAssertEqual(NotificationCoordinator.toRemove([pending[1], pending[4]], preferences: .standard, pause: pause, calendar: utc),
                       ["plt.module.notes.a"])
    }

    func testPauseIsIgnoredWhenTheModuleIsOff() {
        let isolated = makeIsolatedDefaults()
        defer { isolated.defaults.removePersistentDomain(forName: isolated.name) }
        let store = VacationPauseStore(defaults: isolated.defaults)
        store.save(VacationPause(start: nov16(0, 0), end: nil))
        isolated.defaults.set(["core"], forKey: ModuleStore.defaultsKey)
        XCTAssertFalse(store.isPaused(now: nov16(12, 0)))
        isolated.defaults.set(["core", "vacation_mode"], forKey: ModuleStore.defaultsKey)
        XCTAssertTrue(store.isPaused(now: nov16(12, 0)))
    }
}
