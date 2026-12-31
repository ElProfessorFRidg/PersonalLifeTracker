import Foundation

/// Une carte « Pour toi » vue plusieurs jours sans être touchée laisse sa place sur l'Accueil. Son écran la garde. Pur, sur le téléphone.
enum IgnoredPicks {
    static let key: String = "plt.picks.seen"
    /// Vue ce nombre de jours : elle a eu sa chance.
    static let days: Int = 4
    /// Après ce temps sans la montrer, elle peut revenir.
    static let restDays: Int = 90
    static let memory: Int = 120

    struct Seen: Equatable {
        let id: String
        var count: Int
        var last: Int
    }

    private static func number(_ date: Date, _ calendar: Calendar) -> Int {
        return calendar.ordinality(of: .day, in: .era, for: date) ?? 0
    }

    static func decode(_ raw: String) -> [Seen] {
        return raw.split(separator: "\n").compactMap { (line: Substring) -> Seen? in
            let parts: [Substring] = line.split(separator: "|")
            guard parts.count == 3, let count = Int(parts[1]), let last = Int(parts[2]) else { return nil }
            return Seen(id: String(parts[0]), count: count, last: last)
        }
    }

    /// Une carte ne compte qu'une fois par jour.
    static func adding(_ ids: [String], at now: Date, calendar: Calendar, to raw: String) -> String {
        let today: Int = number(now, calendar)
        var list: [Seen] = decode(raw).filter { today - $0.last <= restDays }
        for id in ids where !id.contains("|") && !id.contains("\n") {
            if let index = list.firstIndex(where: { $0.id == id }) {
                if list[index].last == today { continue }
                var one: Seen = list.remove(at: index)
                one.count += 1
                one.last = today
                list.append(one)
            } else {
                list.append(Seen(id: id, count: 1, last: today))
            }
        }
        return list.suffix(memory).map { "\($0.id)|\($0.count)|\($0.last)" }.joined(separator: "\n")
    }

    /// Ce qui a eu ses jours, sans compter aujourd'hui : une carte ne disparaît pas sous les yeux.
    static func tired(_ raw: String, now: Date, calendar: Calendar) -> Set<String> {
        let today: Int = number(now, calendar)
        return Set(decode(raw).filter { (s: Seen) -> Bool in
            today - s.last <= restDays && (s.last == today ? s.count - 1 : s.count) >= days
        }.map { $0.id })
    }

    static func record(_ ids: [String], defaults: UserDefaults = UserDefaults.standard, now: Date = Date(), calendar: Calendar = Calendar.current) {
        let raw: String = defaults.string(forKey: key) ?? ""
        let next: String = adding(ids, at: now, calendar: calendar, to: raw)
        if next != raw { defaults.set(next, forKey: key) }
    }
}

/// Croix touchée trois jours différents pour la même fonction : l'Accueil n'en parle plus pendant trois mois.
enum RefusedPicks {
    static let key: String = "plt.picks.refused"
    static let times: Int = 3

    static func adding(_ moduleID: String, at now: Date, calendar: Calendar, to raw: String) -> String {
        return IgnoredPicks.adding([moduleID], at: now, calendar: calendar, to: raw)
    }

    static func modules(_ raw: String, now: Date, calendar: Calendar) -> Set<String> {
        let today: Int = calendar.ordinality(of: .day, in: .era, for: now) ?? 0
        return Set(IgnoredPicks.decode(raw).filter { $0.count >= times && today - $0.last <= IgnoredPicks.restDays }.map { $0.id })
    }
}
