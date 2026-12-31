import XCTest
@testable import PersonalLifeTracker

/// Une fonction devenue une partie d'une autre : une seule tuile, un seul interrupteur, et rien de perdu.
final class ToolMergesTests: XCTestCase {
    func testEveryPartHasARealHost() {
        for (part, host) in ToolMerges.hosts {
            XCTAssertNotNil(ModuleRegistry.definition(for: part), part)
            XCTAssertNotNil(ModuleRegistry.definition(for: host), host)
            XCTAssertFalse(ToolMerges.isPart(host), "\(host) contient et est contenue")
            XCTAssertNil(ToolTwins.table[part], part)
            XCTAssertNil(ToolLinks.table[part], part)
        }
        for option in ToolMerges.options { XCTAssertTrue(ToolMerges.isPart(option), option) }
        for (id, next) in ToolLinks.table { XCTAssertFalse(ToolMerges.isPart(next), id) }
        for spot in ToolSpot.allCases { XCTAssertTrue(spot.toolIDs.allSatisfy { !ToolMerges.isPart($0) }) }
        XCTAssertTrue(ModuleRegistry.recommendedIDs.allSatisfy { !ToolMerges.isPart($0) })
    }

    /// Le nom d'avant trouve la fonction qui la contient, en premier.
    func testOldNamesStillFindTheirScreen() {
        for (part, host) in ToolMerges.hosts {
            let title: String = ModuleRegistry.definition(for: part)?.title ?? ""
            XCTAssertEqual(ModuleCatalog.ranked(query: title).first?.id, host, title)
        }
        XCTAssertTrue(ModuleCatalog.ranked(query: "nfc").contains { $0.id == "backup_signals" })
        XCTAssertTrue(ModuleCatalog.ranked(query: "icloud").contains { $0.id == "folder_backup" })
        for (id, names) in ToolMerges.formerNames {
            for name in names { XCTAssertEqual(ModuleCatalog.ranked(query: name).first?.id, id, name) }
        }
        XCTAssertTrue(ToolDoors.words(for: ModuleRegistry.definition(for: "folder_backup")!).contains("icloud"))
    }

    func testAPartFollowsItsHost() {
        let on: Set<String> = ToolMerges.settled(["core", "exam_mode"])
        XCTAssertTrue(on.contains("exam_budget"))
        XCTAssertFalse(ToolMerges.settled(["core", "exam_budget"]).contains("exam_budget"))
        // Il lui faut aussi un contrat : pas de contrat, pas de comparaison.
        XCTAssertFalse(ToolMerges.settled(["core", "payslip_check"]).contains("pay_reconciliation"))
        XCTAssertTrue(ToolMerges.settled(["core", "payslip_check", "pay", "contract_hours"]).contains("pay_reconciliation"))
        // Une copie par jour garde son propre choix.
        XCTAssertTrue(ToolMerges.settled(["core", "undo_safety"]).contains("undo_safety"))
        XCTAssertFalse(ToolMerges.settled(["core", "folder_backup"]).contains("undo_safety"))
    }

    func testAPartInUseTurnsItsHostOnOnce() {
        let first = ToolMerges.carried(["core", "end_prediction"], done: [])
        XCTAssertTrue(first.ids.contains("end_of_day_countdown"))
        XCTAssertEqual(first.turnedOn, ["end_of_day_countdown"])
        XCTAssertTrue(ToolMerges.carried(["core", "end_prediction"], done: ["end_prediction"]).turnedOn.isEmpty)
        XCTAssertTrue(ToolMerges.carried(["core", "end_prediction", "end_of_day_countdown"], done: []).turnedOn.isEmpty)
        // Les deux allumées d'origine : la grande coupée, c'est voulu. Une partie allumée exprès, elle, garde son écran.
        XCTAssertFalse(ToolMerges.carried(["core", "now_card", "missing_hours"], done: []).ids.contains("weekly_review"))
        XCTAssertTrue(ToolMerges.carried(["core", "heatmap"], done: []).ids.contains("recaps"))
    }

    func testSwitchesAndLists() {
        XCTAssertEqual(ToolMerges.switched("nfc"), "backup_signals")
        XCTAssertEqual(ToolMerges.switched("undo_safety"), "undo_safety")
        XCTAssertEqual(ToolMerges.switched("pay"), "pay")
        XCTAssertEqual(ToolMerges.hosts(of: ["nfc", "pay", "backup_signals", "pay"]), ["backup_signals", "pay"])
        XCTAssertEqual(RecentTools.decode("exam_budget,exam_mode,pay"), ["exam_mode", "pay"])
        XCTAssertEqual(PinnedTools.decode("end_prediction,pay"), ["end_of_day_countdown", "pay"])
        XCTAssertEqual(ToolHabits.decode("nfc|100").first?.id, "backup_signals")
    }

    func testTheMorningBriefKeepsItsOwnSwitch() {
        XCTAssertEqual(ToolMerges.host(of: "morning_brief"), "smart_notifications")
        XCTAssertEqual(ToolMerges.switched("morning_brief"), "morning_brief")
        // Notifications est toujours là : ça ne fait pas sonner le brief, ni lire l'agenda.
        XCTAssertFalse(ToolMerges.settled(["core"]).contains("morning_brief"))
        XCTAssertFalse(ToolMerges.settled(["core", "blocked_periods"]).contains("calendar_constraints"))
        XCTAssertTrue(ToolMerges.settled(["core", "blocked_periods", "calendar_constraints"]).contains("calendar_constraints"))
        XCTAssertTrue(ToolMerges.settled(["core", "regularity"]).contains("self_compare"))
    }

    /// Une fonction éteinte ne compte plus deux fois, et couper la grande ne demande rien pour ses parties.
    func testCountsAndRequestsIgnoreParts() {
        XCTAssertFalse(ModuleCatalog.optionalModules().contains { ToolMerges.isPart($0.id) })
        XCTAssertNil(ModuleCatalog.changeRequest(for: "exam_mode", turnOn: false, enabled: ["core", "exam_mode", "exam_budget"]))
    }
}

/// Le passage chez quelqu'un qui avait déjà l'app.
final class ModuleStoreMergeTests: XCTestCase {
    private func fresh(_ name: String, enabled: [String]) -> UserDefaults {
        let d: UserDefaults = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        d.set((enabled + ["core"]).sorted(), forKey: ModuleStore.defaultsKey)
        d.set(ModuleRegistry.all.map { $0.id }, forKey: ModuleStore.seenKey)
        return d
    }

    /// « Heure de fin » allumée : « Fin de journée » s'allume, sans se mettre à sonner.
    func testTheHostComesOnQuietly() {
        let d: UserDefaults = fresh("plt.test.merge.quiet", enabled: ["end_prediction"])
        let store: ModuleStore = ModuleStore(defaults: d)
        XCTAssertTrue(store.isActive("end_of_day_countdown"))
        XCTAssertTrue(store.isActive("end_prediction"))
        XCTAssertEqual(d.string(forKey: "plt.end_of_day_countdown.thresholds"), "")
        store.setEnabled("end_of_day_countdown", false)
        XCTAssertFalse(store.isActive("end_prediction"))
        XCTAssertFalse(ModuleStore(defaults: d).isActive("end_of_day_countdown"), "coupée ensuite, elle reste coupée")
    }

    /// Ta liste de départ suit Mode vacances, et l'allumer ne met pas le suivi en pause.
    func testThePackingListLivesInHolidayMode() {
        XCTAssertEqual(ToolMerges.host(of: "vacation_prep"), "vacation_mode")
        let d: UserDefaults = fresh("plt.test.merge.packing", enabled: ["vacation_prep"])
        let store: ModuleStore = ModuleStore(defaults: d)
        XCTAssertTrue(store.isActive("vacation_mode"))
        XCTAssertTrue(store.isActive("vacation_prep"))
        XCTAssertNil(VacationPauseStore(defaults: d).load())
    }

    /// Une vieille pause oubliée ne coupe pas le suivi.
    func testAnOldHolidayPauseDoesNotComeBack() {
        let d: UserDefaults = fresh("plt.test.merge.pause", enabled: ["return_recap"])
        VacationPauseStore(defaults: d).save(VacationPause(start: Date(timeIntervalSince1970: 0), end: nil))
        let store: ModuleStore = ModuleStore(defaults: d)
        XCTAssertTrue(store.isActive("vacation_mode"))
        XCTAssertNil(VacationPauseStore(defaults: d).load())
    }

    /// Une clôture oubliée dans une fonction coupée ne change pas la paie en revenant avec elle.
    func testAnOldClosingDayDoesNotComeBack() {
        let file: JSONFileStore<ArgentPeriodData> = ArgentStore.file("pay_period")
        let before: ArgentPeriodData = ArgentPeriodData.load()
        defer { file.save(before) }
        file.save(ArgentPeriodData(closingDays: ["a": 20], reminder: true))
        XCTAssertTrue(ModuleStore(defaults: fresh("plt.test.merge.closing", enabled: ["employment", "pay"])).isActive("pay_period"))
        XCTAssertEqual(ArgentPeriodData.load(), ArgentPeriodData())
        file.save(ArgentPeriodData(closingDays: ["a": 20], reminder: true))
        _ = ModuleStore(defaults: fresh("plt.test.merge.closing2", enabled: ["employment", "pay", "pay_period"]))
        XCTAssertEqual(ArgentPeriodData.load().closingDays["a"], 20)
    }

    /// Un réglage qui était coupé reste sans effet, mais n'a plus d'interrupteur en double.
    func testSettingsAreAlwaysThereAndKeepWhatYouChose() {
        let off: UserDefaults = fresh("plt.test.merge.settings", enabled: ["employment"])
        off.set(true, forKey: "plt.biometric_lock.on")
        var quiet: NotificationPreferences = .standard
        quiet.quietHoursOn = false
        NotificationPreferencesStore(defaults: off).save(quiet)
        let store: ModuleStore = ModuleStore(defaults: off)
        for id in ToolMerges.settings { XCTAssertTrue(store.isActive(id), id) }
        XCTAssertFalse(off.bool(forKey: "plt.biometric_lock.on"))
        XCTAssertEqual(off.object(forKey: "plt.privacy_shield.switcher") as? Bool, false)
        XCTAssertEqual(off.object(forKey: "plt.folder_backup.auto") as? Bool, false)
        XCTAssertEqual(NotificationPreferencesStore(defaults: off).load(), .standard)
        // Une seule fois : ce que tu choisis après reste.
        off.set(true, forKey: "plt.biometric_lock.on")
        ModuleStore(defaults: off).setEnabled("privacy_shield", false)
        XCTAssertTrue(ModuleStore(defaults: off).isActive("privacy_shield"))
        XCTAssertTrue(off.bool(forKey: "plt.biometric_lock.on"))
    }

    func testSettingsLeaveTheSwitchesButNotTheSearch() {
        let switches: Set<String> = Set(ModuleCatalog.optionalModules().map { $0.id })
        XCTAssertTrue(switches.isDisjoint(with: ToolMerges.settings))
        XCTAssertEqual(ModuleCatalog.ranked(query: "Face ID").first?.id, "privacy_shield")
        XCTAssertEqual(ModuleCatalog.ranked(query: "sauvegarde").first?.id, "folder_backup")
    }

    func testAlreadyOnKeepsItsReminders() {
        let d: UserDefaults = fresh("plt.test.merge.keep", enabled: ["end_prediction", "end_of_day_countdown"])
        d.set("30", forKey: "plt.end_of_day_countdown.thresholds")
        XCTAssertTrue(ModuleStore(defaults: d).isActive("end_of_day_countdown"))
        XCTAssertEqual(d.string(forKey: "plt.end_of_day_countdown.thresholds"), "30")
    }

    /// Toucher une partie bascule la fonction qui la contient, une option bascule la sienne.
    func testSwitchingAPart() {
        let d: UserDefaults = fresh("plt.test.merge.switch", enabled: [])
        let store: ModuleStore = ModuleStore(defaults: d)
        store.setEnabled("nfc", true)
        XCTAssertTrue(store.isActive("backup_signals"))
        store.setEnabled("tamper_log", true)
        XCTAssertTrue(store.isActive("tamper_log"))
        XCTAssertFalse(store.isActive("proof_pack"))
    }
}

/// Sessions, semaine par semaine.
final class SessionWeekTests: XCTestCase {
    private func item(_ start: Date, _ hours: Double?, _ activity: ActivityType = .work, isConfirmed: Bool = true, doubt: Bool = false) -> SessionListItem {
        return SessionListItem(id: UUID(), start: start, end: hours.map { start.addingTimeInterval($0 * 3600) }, activity: activity, isConfirmed: isConfirmed, hasUnresolvedDoubt: doubt)
    }

    func testAWeekKeepsWhatTouchesIt() {
        let cal: Calendar = TestCalendar.paris
        let week: DateInterval = DateInterval(start: makeDate(cal, 2026, 12, 21, 0, 0), end: makeDate(cal, 2026, 12, 28, 0, 0))
        let night: SessionListItem = item(makeDate(cal, 2026, 12, 20, 22, 0), 8)
        let running: SessionListItem = item(makeDate(cal, 2026, 12, 27, 9, 0), nil)
        let before: SessionListItem = item(makeDate(cal, 2026, 12, 20, 9, 0), 4)
        let after: SessionListItem = item(makeDate(cal, 2026, 12, 28, 0, 0), 4)
        XCTAssertEqual(SessionRules.items([night, running, before, after], in: week), [night, running])
    }

    func testWhatWaitsForAnAnswer() {
        let day: Date = makeDate(TestCalendar.paris, 2026, 12, 21, 9, 0)
        XCTAssertTrue(SessionRules.needsAnswer(item(day, 3, isConfirmed: false)))
        XCTAssertTrue(SessionRules.needsAnswer(item(day, 3, doubt: true)))
        XCTAssertTrue(SessionRules.needsAnswer(item(day, 3, .unknown)))
        XCTAssertFalse(SessionRules.needsAnswer(item(day, 3)))
        XCTAssertFalse(SessionRules.needsAnswer(item(day, nil, isConfirmed: false)))
    }
}
