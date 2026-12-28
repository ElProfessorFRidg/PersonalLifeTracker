import SwiftUI

/// Tout ce que l'onglet Outils affiche, calculé une fois et pas à chaque rendu.
struct OutilsBoard {
    var tools: [ModuleDefinition] = []
    /// Fonctions éteintes qui ont un écran : la recherche les propose à activer.
    var inactive: [ModuleDefinition] = []
    var groups: [ModuleCatalog.Group] = []
    var values: [String: OutilsValue] = [:]
    /// Ce qui manque aux fonctions sans chiffre : « Ajoute ton taux ».
    var missing: [String: String] = [:]
    var nextClass: Date? = nil
    var running: ActivityType? = nil
    /// Les matières de l'emploi du temps, pour reconnaître un devoir tapé.
    var subjects: [String] = []
}

/// Garde le dernier calcul tant que les données, les fonctions actives et la minute ne changent pas.
@MainActor
final class OutilsCache {
    private struct Key: Equatable {
        let facts: AppFacts
        let enabled: Set<String>
        let minute: Int
        let visit: Int
    }

    /// Fonctions qui ont un écran : cherchées une seule fois, ça ne change pas pendant que l'app tourne.
    private var withScreen: Set<String>? = nil
    private var key: Key? = nil
    private var stored: OutilsBoard = OutilsBoard()
    private var searchFacts: AppFacts? = nil
    private var searchIndex: BLSearchIndex = BLSearchIndex()

    func board(facts: AppFacts, modules: ModuleStore, visit: Int, money: (Double) -> String) -> OutilsBoard {
        let now: Date = Date()
        let wanted: Key = Key(facts: facts, enabled: modules.enabledIDs, minute: Int(now.timeIntervalSince1970) / 60, visit: visit)
        if key == wanted { return stored }
        stored = make(facts: facts, modules: modules, now: now, money: money)
        key = wanted
        return stored
    }

    /// Sessions, lieux, créneaux et employeurs cherchables, préparés à la première recherche.
    func index(facts: AppFacts) -> BLSearchIndex {
        if let known = searchFacts, known == facts { return searchIndex }
        searchIndex = BLSearchIndex(BilansSearch.items(facts: facts, now: Date(), calendar: Calendar.current))
        searchFacts = facts
        return searchIndex
    }

    private func screens() -> Set<String> {
        if let known = withScreen { return known }
        var ids: Set<String> = []
        for module in ModuleRegistry.all where ModuleScreens.hasScreen(module.id) { ids.insert(module.id) }
        withScreen = ids
        return ids
    }

    private func make(facts: AppFacts, modules: ModuleStore, now: Date, money: (Double) -> String) -> OutilsBoard {
        var board: OutilsBoard = OutilsBoard()
        let withScreen: Set<String> = screens()
        board.tools = ModuleCatalog.optionalModules().filter { modules.isActive($0.id) && withScreen.contains($0.id) }
        board.inactive = ModuleCatalog.optionalModules().filter { $0.isAvailable && !modules.isActive($0.id) && withScreen.contains($0.id) }
        let ids: Set<String> = Set(board.tools.map { $0.id })
        let shown: Set<String> = ToolTwins.visible(ids)
        board.groups = ModuleCatalog.groups()
            .map { ModuleCatalog.Group(theme: $0.theme, modules: $0.modules.filter { shown.contains($0.id) }) }
            .filter { !$0.modules.isEmpty }
        board.running = HoursWaiting.asClocked(facts, now: now, calendar: Calendar.current).running?.activity
        let calendar: Calendar = Calendar.current
        let school: EcoleSnapshot = EcoleSnapshotLoader.load()
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: school, active: ids, from: now, days: 14, calendar: calendar)
        // Sur tout l'emploi du temps : en vacances, les quinze prochains jours sont vides sans que rien ne manque.
        let hasClasses: Bool = !school.timetable.courses.isEmpty || facts.shifts.contains(where: { $0.activity == .education })
        board.subjects = school.timetable.courses.map { $0.subject }.reduce(into: []) { if !$1.isEmpty && !$0.contains($1) { $0.append($1) } }
        board.nextClass = classes.first(where: { $0.start > now })?.start
        let hasRate: Bool = ArgentJob.from(facts: facts, now: now, calendar: calendar).hasRate
        for id in ids {
            board.values[id] = OutilsCache.value(id, facts: facts, classes: classes, active: ids, now: now, calendar: calendar, money: money)
            guard board.values[id] == nil else { continue }
            board.missing[id] = OutilsValues.missing(id, facts: facts, hasRate: hasRate, hasClasses: hasClasses,
                                                     now: now, calendar: calendar)
        }
        return board
    }

    private static let keptTrophees: Kept<SlowKey, [Trophee]> = Kept()

    static func value(_ id: String, facts: AppFacts, classes: [ClassSlot], active: Set<String>, now: Date, calendar: Calendar,
                      money: (Double) -> String) -> OutilsValue? {
        switch id {
        case "contract_hours":
            return OutilsValues.contractHours(facts: facts, now: now, calendar: calendar)
        case "pay":
            let jobs = ArgentJob.every(facts: facts, during: FactPeriods.month(now, calendar: calendar), now: now, calendar: calendar).map { (job: $0, config: ArgentConfig.load(facts: facts, job: $0)) }
            return OutilsValues.pay(facts: facts, jobs: jobs, closings: PayMonth.closings(isActive: active.contains("pay_period")), now: now, calendar: calendar, money: money)
        case "school_timetable":
            let school: SchoolCalendarStore = SchoolCalendarStore()
            return OutilsValues.nextClass(classes, now: now, calendar: calendar)
                ?? OutilsValues.backToSchool(school.allBreaks(), zone: school.zone, now: now, calendar: calendar)
        case "availability_planner":
            return OutilsValues.freeSlots(EchAvailabilityReader.statuses(facts: facts, offset: 1, active: active, now: now, calendar: calendar))
        case "end_of_day_countdown":
            return OutilsValues.endOfDay(facts: HoursWaiting.asClocked(facts.withClassDays(calendar: calendar), now: now, calendar: calendar), now: now, calendar: calendar)
        case "load_forecast":
            return OutilsValues.nextWeekLoad(facts: facts, now: now, calendar: calendar)
        case "leave":
            return OutilsValues.nextLeave(facts: facts, now: now, calendar: calendar)
        case "holiday_outlook":
            return OutilsValues.nextHoliday(now: now, calendar: calendar)
        case "pay_date":
            let key: String = ArgentJob.from(facts: facts, now: now, calendar: calendar).employerKey
            return OutilsValues.payDay(rule: ArgentPayDateData.load().rules[key], now: now, calendar: calendar)
        case "until_payday":
            let key: String = ArgentJob.from(facts: facts, now: now, calendar: calendar).employerKey
            return OutilsValues.untilPayday(NotedActions.untilPayday(facts: facts, now: now, calendar: calendar), rule: ArgentPayDateData.load().rules[key],
                                            now: now, calendar: calendar, money: money)
        case "employment":
            return OutilsValues.contractEnd(facts: facts, now: now, calendar: calendar)
        case "weekly_review":
            return OutilsValues.toConfirm(facts: facts)
        case "month_forecast":
            return OutilsValues.monthEnd(facts: facts, closings: PayMonth.closings(isActive: active.contains("pay_period")), now: now, calendar: calendar)
        case "premium_planner":
            return OutilsValues.workedHoliday(facts: facts, now: now, calendar: calendar)
        case "exam_mode":
            return OutilsValues.exam(ExamModeStore().period()?.next(after: now), now: now, calendar: calendar)
        case "homework":
            return OutilsValues.homework(HomeworkData.load(), now: now, calendar: calendar)
        case "flashcards":
            return OutilsValues.flashcards(FlashcardData.load(), now: now, calendar: calendar)
        case "parcoursup":
            return OutilsValues.parcoursup(now: now, calendar: calendar)
        case "job_hunt":
            return OutilsValues.jobHunt(JobHuntData.load())
        case "shopping_list":
            return OutilsValues.groceries(GroceryData.load())
        case TillCodes.moduleID:
            return OutilsValues.tillCodes(TillCodesData.load())
        case "wallet_cards":
            return OutilsValues.cards(WalletCardsData.load(), facts: facts)
        case "big_day":
            return OutilsValues.bigDay(BigDaysData.load(), now: now, calendar: calendar)
        case "appointments":
            return OutilsValues.appointment(facts.shifts, now: now, calendar: calendar)
        case "subscriptions":
            return OutilsValues.subscriptions(SubscriptionsData.load(), now: now, calendar: calendar)
        case "debts":
            return OutilsValues.debts(DebtsData.load())
        case "grades":
            return OutilsValues.grades(GradesData.load())
        case "todos":
            return OutilsValues.todos(TodosData.load(), now: now, calendar: calendar)
        case "driving_licence":
            return OutilsValues.driving(DrivingData.load(), now: now, calendar: calendar)
        case "bac_grade":
            return OutilsValues.bac(BacGrades.load())
        case "rest_alert":
            return OutilsValues.daysInARow(facts: facts, now: now, calendar: calendar)
        case "wake_alarm":
            let alarms: [WakeAlarm] = WakeAlarmService.alarms(facts: facts, settings: WakeAlarmService.store.load(defaultValue: WakeAlarmSettings()))
            return OutilsValues.wake(alarms.first(where: { $0.isOn })?.date, now: now, calendar: calendar)
        case "school_calendar":
            let school: SchoolCalendarStore = SchoolCalendarStore()
            return OutilsValues.schoolBreak(school.allBreaks(), zone: school.zone, now: now, calendar: calendar)
        case "shift_swaps":
            return OutilsValues.swaps(EchStores.swaps.load(defaultValue: []))
        case "extra_time":
            return OutilsValues.extraTime(CTExtraTimeView.store.load(defaultValue: []), now: now, calendar: calendar)
        case "tips":
            return OutilsValues.tips(TipsData.load().tips, now: now, calendar: calendar, money: money)
        case "schedule_rotation":
            return OutilsValues.rotation(facts: facts, saved: HorStores.rotation.load(defaultValue: HorRotation(anchor: now, weeks: [])), now: now, calendar: calendar)
        case "travel_cost":
            return OutilsValues.travel(ArgentTravelData.load(), facts: facts, now: now, calendar: calendar, money: money)
        case "savings":
            return OutilsValues.savings(ArgentSavingsData.load().goals)
        case "expenses":
            return OutilsValues.expenses(ArgentExpensesData.load().expenses, now: now, calendar: calendar, money: money)
        case "experience_log":
            return OutilsValues.experience(facts: facts, now: now, calendar: calendar)
        case Resolutions.moduleID:
            return OutilsValues.resolutions(ResolutionsData.load(), facts: facts, now: now, calendar: calendar)
        case "trophees":
            return OutilsValues.trophees(keptTrophees(SlowKey(facts, now: now, every: 900, calendar: calendar)) {
                Trophees.all(facts: facts, now: now, calendar: calendar)
            })
        case "data_trust":
            return OutilsValues.trust(facts: facts, now: now, calendar: calendar)
        default:
            return nil
        }
    }
}
