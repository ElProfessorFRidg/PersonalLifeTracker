import XCTest
@testable import PersonalLifeTracker

final class AppFactsTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    func testCountedMinutesUsesFullHoursOrExact() {
        let s: SessionFact = SessionFact(start: nov16(17, 56), end: nov16(21, 0))
        XCTAssertEqual(s.countedMinutes(base: .fullHours, now: nov16(22, 0), calendar: cal), 180)
        XCTAssertEqual(s.countedMinutes(base: .exact, now: nov16(22, 0), calendar: cal), 184)
    }

    func testWeekGoesFromMondayToMonday() {
        let sunday: Date = makeDate(cal, 2026, 11, 22, 23, 30)
        let week: DateInterval = FactPeriods.week(sunday, calendar: cal)
        XCTAssertEqual(week.start, nov16(0, 0))
        XCTAssertEqual(week.end, makeDate(cal, 2026, 11, 23, 0, 0))
        XCTAssertEqual(FactPeriods.week(sunday, calendar: cal, offset: -1).start, makeDate(cal, 2026, 11, 9, 0, 0))
    }

    func testMonthAndDaysAcrossYearEnd() {
        let month: DateInterval = FactPeriods.month(makeDate(cal, 2026, 12, 15, 12, 0), calendar: cal)
        XCTAssertEqual(month.end, makeDate(cal, 2027, 1, 1, 0, 0))
        XCTAssertEqual(FactPeriods.days(in: month, calendar: cal).count, 31)
    }

    func testContractAndRateOnADay() {
        let c: ContractFact = ContractFact(start: makeDate(cal, 2026, 9, 1, 0, 0), end: makeDate(cal, 2026, 12, 9, 0, 0), weeklyHours: 13, hourlyGross: 12)
        var facts: AppFacts = AppFacts()
        facts.contracts = [c]
        facts.rates = [RateFact(contractID: c.id, effective: nov17(0, 0), hourlyGross: 13)]
        XCTAssertEqual(facts.contract(on: makeDate(cal, 2026, 12, 9, 18, 0), calendar: cal)?.id, c.id)
        XCTAssertNil(facts.contract(on: makeDate(cal, 2026, 12, 10, 0, 0), calendar: cal))
        XCTAssertEqual(facts.hourlyGross(on: nov16(12, 0), contract: c), 12)
        XCTAssertEqual(facts.hourlyGross(on: nov17(12, 0), contract: c), 13)
        facts.sessions = [SessionFact(start: nov16(9, 0), end: nov16(11, 0)), SessionFact(start: nov17(9, 0), end: nov17(11, 0))]
        let gross: Double? = facts.grossEstimate(in: FactPeriods.week(nov16(0, 0), calendar: cal), now: nov17(20, 0), calendar: cal)
        XCTAssertEqual(gross ?? 0, 50, accuracy: 0.001)
    }

    func testNoRateMeansNoEstimate() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(start: nov16(9, 0), end: nov16(11, 0))]
        XCTAssertNil(facts.grossEstimate(in: FactPeriods.week(nov16(0, 0), calendar: cal), now: nov17(0, 0), calendar: cal))
    }

    func testNudgeRankingDropsDismissedAndSortsByPriority() {
        let a: ModuleNudge = ModuleNudge(id: "a", moduleID: "notes", priority: 40, symbol: "x", title: "", message: "")
        let b: ModuleNudge = ModuleNudge(id: "b", moduleID: "notes", priority: 100, symbol: "x", title: "", message: "")
        let c: ModuleNudge = ModuleNudge(id: "c", moduleID: "notes", priority: 70, symbol: "x", title: "", message: "")
        XCTAssertEqual(NudgeRanking.ranked([a, b, c, a], dismissed: ["c"]).map { $0.id }, ["b", "a"])
        XCTAssertEqual([a, b, c].map { $0.isInformative }, [true, false, false])
    }

    func testReminderFilterSkipsPastAndQuietHours() {
        let list: [ModuleReminder] = [
            ModuleReminder(key: "past", date: nov16(9, 0), title: "", body: ""),
            ModuleReminder(key: "quiet", date: nov16(23, 0), title: "", body: ""),
            ModuleReminder(key: "ok", date: nov17(9, 0), title: "", body: "")
        ]
        XCTAssertEqual(ModuleReminderScheduler.usable(list, now: nov16(12, 0), calendar: cal).map { $0.key }, ["ok"])
    }

    func testRemindersOfDisabledModulesAreRemoved() {
        let pending: [String] = ["plt.module.recaps.month0", "plt.module.short_night.2026-11-17", "autre.id"]
        let removed: [String] = ModuleReminderScheduler.identifiersToRemove(pending, isEnabled: { $0 == "recaps" })
        XCTAssertEqual(removed, ["plt.module.short_night.2026-11-17"])
    }

    func testWipeRemovesModuleDataButKeepsSettingsAndLock() {
        let keys: [String] = ["plt.recaps.x", "plt.travel.settings", "plt.habits.model", "plt.exam.period", "plt.settings.theme", "plt.school.zone", "plt.biometric_lock.on", "plt.modules.enabled", "AppleLanguages", "plt.profile.firstName",
                              "plt.planning.profileNames"]
        XCTAssertEqual(DataWipe.keysToRemove(keys), ["plt.exam.period", "plt.habits.model", "plt.planning.profileNames", "plt.profile.firstName", "plt.recaps.x", "plt.travel.settings"])
    }

    func testPinnedToolsToggle() {
        XCTAssertEqual(PinnedTools.toggled("b", in: "a"), "a,b")
        XCTAssertEqual(PinnedTools.toggled("a", in: "a,b"), "b")
    }

    @MainActor
    func testEveryModuleHasAnIconAndGroupsDoNotOverlap() {
        for m in ModuleRegistry.all where !m.isMandatory {
            XCTAssertNotNil(ModuleIcons.table[m.id], m.id)
        }
        let ids: [String] = ModuleScreens.groups.flatMap { $0.ids }
        XCTAssertEqual(ids.count, Set(ids).count)
        let known: Set<String> = Set(ModuleRegistry.all.map { $0.id })
        XCTAssertTrue(Set(ids).isSubset(of: known))
    }

    /// Un module annoncé comme disponible dans un groupe doit s'ouvrir pour de vrai.
    @MainActor
    func testAvailableGroupModulesHaveAScreen() {
        for group in ModuleScreens.groups {
            for id in group.ids where ModuleRegistry.definition(for: id)?.isAvailable == true {
                XCTAssertNotNil(group.screen(for: id), id)
            }
        }
    }
}
