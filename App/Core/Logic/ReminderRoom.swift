import Foundation

/// iOS ne garde que 64 rappels programmés et jette le reste sans rien dire. Les plus proches passent d'abord. Pur.
enum ReminderRoom {
    /// Quatre places restent libres pour une question du moment ou le test.
    static let maxPending: Int = 60

    /// Un rappel dont l'heure vient de toi ne cède jamais sa place.
    private static func isAsked(_ id: String) -> Bool { return id.contains("." + Todos.askedKey) }

    /// `evicted` : rappels déjà posés, plus lointains, qui cèdent leur place. Rouvrir l'app les reprogramme.
    static func fitting(_ new: [ModuleReminder], pending: [(id: String, date: Date?)], limit: Int = maxPending) -> (added: [ModuleReminder], evicted: [String]) {
        var free: Int = limit - pending.count
        // Sans date, il se répète ou part tout de suite : on n'y touche pas.
        var far: [(id: String, date: Date)] = pending.compactMap { (one: (id: String, date: Date?)) -> (id: String, date: Date)? in
            guard let date = one.date, one.id.hasPrefix("plt.module."), !isAsked(one.id) else { return nil }
            return (one.id, date)
        }.sorted { $0.date < $1.date }
        var evicted: [String] = []
        // Déjà trop de rappels posés : les plus lointains partent.
        while free < 0, let last = far.popLast() {
            evicted.append(last.id)
            free += 1
        }
        var added: [ModuleReminder] = []
        for one in new.sorted(by: { $0.isAsked == $1.isAsked ? $0.date < $1.date : $0.isAsked }) {
            if free > 0 {
                free -= 1
            } else if let last = far.last, one.isAsked || last.date > one.date {
                evicted.append(last.id)
                far.removeLast()
            } else {
                continue
            }
            added.append(one)
        }
        return (added, evicted)
    }
}
