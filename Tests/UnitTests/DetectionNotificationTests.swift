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
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(23, 30), calendar: utc), .quietHours)
    }

    /// Un vieux réglage « maximum par jour » se relit sans perdre le reste.
    func testOldDailyMaximumIsIgnored() throws {
        let old: String = #"{"quietHoursOn":true,"quietStartHour":21,"quietEndHour":6,"maxPerDay":1,"mutedTypes":["recaps"]}"#
        let prefs: NotificationPreferences = try JSONDecoder().decode(NotificationPreferences.self, from: Data(old.utf8))
        XCTAssertEqual(prefs.quietStartHour, 21)
        XCTAssertEqual(prefs.mutedTypes, ["recaps"])
        let pending: [PendingReminder] = (8..<20).map { PendingReminder(id: "plt.module.notes.\($0)", date: nov16($0, 0)) }
        XCTAssertEqual(NotificationCoordinator.toRemove(pending, preferences: prefs, pause: nil, calendar: utc), [], "douze rappels, aucun retiré")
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

    func testCustomQuietHoursAndMutedTypeAreRead() {
        var prefs = NotificationPreferences()
        prefs.quietStartHour = 20
        prefs.quietEndHour = 8
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(20, 0), calendar: utc, preferences: prefs), .quietHours)
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(7, 59), calendar: utc, preferences: prefs), .quietHours)
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(8, 0), calendar: utc, preferences: prefs), .send)
        prefs.setMuted("arrival", true)
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(10, 0), calendar: utc, preferences: prefs, kind: .arrival), .mutedType)
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(10, 0), calendar: utc, preferences: prefs, kind: .departure), .send)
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
        XCTAssertEqual(DetectionNotificationRules.verdict(now: nov16(12, 0), calendar: utc, isOnVacation: true), .vacation)
    }

    func testCoordinatorRemovesOnlyWhatTheUserRefuses() {
        var prefs = NotificationPreferences()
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
                       ["plt.module.badge_reminder.a", "plt.module.notes.d"])
        let pause = VacationPause(start: nov16(0, 0), end: nov17(0, 0))
        XCTAssertEqual(NotificationCoordinator.toRemove([pending[1], pending[4]], preferences: .standard, pause: pause, calendar: utc),
                       ["plt.module.notes.a"])
    }

    /// Un service qui finit à minuit : la fin de pause et la fin de service sonnent, le reste se tait.
    func testRemindersOfAShiftRingAtNight() {
        let night: Date = nov16(23, 15)
        let pending: [PendingReminder] = ["travel_departure", "breaks", "end_of_day_countdown", "departure_checklist", "badge_reminder", "contract_hours", "notes"]
            .map { PendingReminder(id: "plt.module.\($0).a", date: night) }
        XCTAssertEqual(NotificationCoordinator.toRemove(pending, preferences: .standard, pause: nil, calendar: utc), ["plt.module.notes.a"])
        let one: [ModuleReminder] = [ModuleReminder(key: "a", date: night, title: "", body: "")]
        XCTAssertTrue(ModuleReminderScheduler.usable(one, now: nov16(12, 0), calendar: utc).isEmpty)
        XCTAssertEqual(ModuleReminderScheduler.usable(one, now: nov16(12, 0), calendar: utc, isAwake: true).count, 1)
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
