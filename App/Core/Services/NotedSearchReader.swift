import Foundation

/// Ce que tu as noté, lu dans les fonctions allumées seulement.
enum NotedSearchReader {
    @MainActor
    static func items(settings: AppSettings) -> [BLSearchItem] {
        func isOn(_ id: String) -> Bool { return ModuleFlag.isEnabled(id) }
        let hidden: Bool = UserDefaults.standard.bool(forKey: PayPreferences.Key.hideAmounts)
        let money: ArgentMoney = ArgentMoney(settings: settings, hidden: hidden)
        var all: NotedSource = NotedSource()
        if isOn("place_memos") { all.memos = BLMemosView.store.load(defaultValue: []) }
        if isOn("notes") { all.days = DayNoteStore.shared.notes }
        if isOn("todos") { all.todos = TodosData.load().items }
        if isOn("homework") { all.homework = HomeworkData.load().items }
        if isOn("expenses") { all.expenses = ArgentExpensesData.load().expenses }
        if isOn("subscriptions") { all.subscriptions = SubscriptionsData.load().items }
        if isOn("debts") { all.debts = DebtsData.load().items }
        if isOn("savings") { all.goals = ArgentSavingsData.load().goals }
        if isOn("work_contacts") { all.contacts = CTContactsView.store.load(defaultValue: []) }
        if isOn("contract_journal") { all.journal = CTJournalView.store.load(defaultValue: []) }
        if isOn("internship_log") { all.intern = CTInternshipView.store.load(defaultValue: []) }
        if isOn("experience_log") { all.experiences = CTExperienceView.store.load(defaultValue: []) }
        if isOn("big_day") { all.bigDays = BigDaysData.load().days }
        if isOn("grades") { all.grades = GradesData.load().items }
        if isOn("wallet_cards") { all.cards = WalletCardsData.load().cards }
        if isOn("till_codes") { all.codes = TillCodesData.load().codes }
        if isOn("shopping_list") { all.groceries = GroceryData.load().items }
        return NotedSearch.items(all, money: { money.text($0) }, calendar: Calendar.current)
    }
}
