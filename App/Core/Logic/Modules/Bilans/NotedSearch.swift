import Foundation

/// Tout ce que tu as noté dans les fonctions allumées, pour la recherche.
struct NotedSource {
    var memos: [BLMemo] = []
    var days: [DayNote] = []
    var todos: [Todo] = []
    var homework: [Homework] = []
    var expenses: [ArgentExpense] = []
    var subscriptions: [Subscription] = []
    var debts: [Debt] = []
    var goals: [ArgentGoal] = []
    var contacts: [CTContact] = []
    var journal: [CTJournalEntry] = []
    var intern: [CTInternDay] = []
    var experiences: [CTExperience] = []
    var bigDays: [BigDay] = []
    var grades: [Grade] = []
    var cards: [WalletCard] = []
    var codes: [TillCode] = []
    var groceries: [GroceryItem] = []
}

/// « Kiné », « Lina », « Netflix » : ce que tu as écrit ailleurs que dans tes heures. Pur.
enum NotedSearch {
    /// Le moins oublié d'abord : ce qui reste à faire, puis le plus récent.
    static func items(_ all: NotedSource, money: (Int) -> String, calendar: Calendar) -> [BLSearchItem] {
        var result: [BLSearchItem] = []
        func add(_ module: String, _ id: String, _ title: String, _ parts: [String], _ extra: String) {
            let name: String = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { return }
            result.append(BLSearchItem(id: "n-\(module)-\(id)", kind: .noted(module), title: name, subtitle: parts.filter { !$0.isEmpty }.joined(separator: ", "), extra: extra))
        }
        func low(_ date: Date) -> String { return DonneesText.ordinal(DonneesText.day(date, calendar: calendar)) }
        func day(_ date: Date) -> String { return DonneesText.capitalized(low(date)) }
        for one in all.todos.sorted(by: { ($0.doneAt == nil ? 0 : 1, $1.made) < ($1.doneAt == nil ? 0 : 1, $0.made) }) {
            add("todos", one.id, one.text, [one.doneAt == nil ? "À faire" : "Fait", one.day.map { low($0) } ?? ""], "chose a faire todo")
        }
        for one in all.homework.sorted(by: { $0.due > $1.due }) {
            add("homework", one.id, one.text, [one.subject, one.doneAt == nil ? "pour \(low(one.due))" : "fait"], "devoir")
        }
        for one in all.memos where !one.archived { add("place_memos", one.id.uuidString, one.text, ["Mémo"], "note") }
        for one in all.days.sorted(by: { $0.day > $1.day }) {
            add("notes", one.id.uuidString, String(one.text.prefix(80)), [day(one.day), one.tags.joined(separator: ", ")], "note journee")
        }
        for one in all.contacts { add("work_contacts", one.id.uuidString, one.name, [one.role, one.phone, one.note], "contact numero") }
        for one in all.bigDays.sorted(by: { $0.date > $1.date }) { add("big_day", one.id, one.name, [day(one.date)], "grand jour") }
        for one in all.subscriptions { add("subscriptions", one.id, one.name, [money(one.cents), one.stoppedAt == nil ? "" : "arrêté"], "abonnement") }
        for one in all.debts.sorted(by: { $0.date > $1.date }) {
            add("debts", one.id, one.who, [money(abs(one.cents)), one.why, one.paidAt == nil ? "" : "réglé"], "dette pret")
        }
        for one in all.goals { add("savings", one.id, one.name, ["Objectif de \(money(one.targetCents))"], "epargne economie") }
        for one in all.expenses.sorted(by: { $0.date > $1.date }) {
            add("expenses", one.id, one.note.isEmpty ? one.category : one.note, [money(one.cents), one.note.isEmpty ? "" : one.category, low(one.date)], "depense achat")
        }
        for one in all.grades.sorted(by: { $0.date > $1.date }) { add("grades", one.id, one.subject, [Grades.text(one), low(one.date)], "note controle") }
        for one in all.cards { add("wallet_cards", one.id, one.name, ["Carte de fidélité"], "carte") }
        for one in all.codes { add("till_codes", one.id, one.name, ["Code \(one.code)"], "caisse") }
        for one in all.groceries where !one.isTaken { add("shopping_list", one.id, one.name, ["Liste de courses", one.amount], "courses") }
        for one in all.journal.sorted(by: { $0.date > $1.date }) { add("contract_journal", one.id.uuidString, one.title, [day(one.date), one.note], "journal contrat") }
        for one in all.intern.sorted(by: { $0.date > $1.date }) {
            add("internship_log", one.id.uuidString, [one.tasks, one.learned, one.skills, one.difficulties].first { !$0.isEmpty } ?? "", ["Stage", low(one.date)], "\(one.skills) \(one.learned) \(one.difficulties)")
        }
        for one in all.experiences { add("experience_log", one.id.uuidString, one.role, [one.organisation, one.period, one.missions], "experience cv") }
        return result
    }
}
