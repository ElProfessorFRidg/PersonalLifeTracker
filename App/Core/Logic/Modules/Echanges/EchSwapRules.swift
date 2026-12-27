import Foundation

/// Un remplacement (section 68). N'écrase jamais le planning ni les sessions.
struct EchReplacement: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var date: Date
    var minutes: Int
    var forWhom: String = ""
    var askedBy: String = ""
    var reason: String = ""
    /// Session ou créneau marqué, pour ne pas le proposer deux fois.
    var sourceID: UUID? = nil
}

enum EchSwapDirection: String, Codable, CaseIterable, Identifiable {
    case took
    case gave
    case crossed

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .took: return "J'ai pris son créneau"
        case .gave: return "Il ou elle a pris le mien"
        case .crossed: return "Échange croisé"
        }
    }
}

enum EchSwapStatus: String, Codable, CaseIterable, Identifiable {
    case planned
    case done
    case toReturn
    case returned
    case cancelled

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .planned: return "Prévu"
        case .done: return "Fait"
        case .toReturn: return "À rendre"
        case .returned: return "Rendu"
        case .cancelled: return "Annulé"
        }
    }

    /// Tant que ce n'est ni rendu ni annulé, l'échange compte dans le solde.
    var isOpen: Bool { return self == .planned || self == .done || self == .toReturn }
}

struct EchSwap: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var date: Date
    var person: String
    var direction: EchSwapDirection
    var status: EchSwapStatus = .planned
    var minutes: Int
    var dueDate: Date? = nil
    var note: String = ""
}

struct EchBalance: Equatable {
    /// Ce qu'on me doit, en minutes.
    var owedToMe: Int = 0
    var iOwe: Int = 0
}

enum EchSwapRules {
    /// Le créneau donné, et lui seul : même début, sinon la durée la plus proche. Le matin que tu gardes reste au planning.
    static func given(_ swap: EchSwap, among shifts: [ShiftFact], calendar: Calendar) -> ShiftFact? {
        let day: [ShiftFact] = shifts.filter { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: swap.date) }
        return day.first { $0.start == swap.date } ?? day.min { abs($0.minutes - swap.minutes) < abs($1.minutes - swap.minutes) }
    }

    static func balance(_ swaps: [EchSwap]) -> EchBalance {
        var result: EchBalance = EchBalance()
        for s in swaps where s.status.isOpen {
            switch s.direction {
            case .took: result.owedToMe += s.minutes
            case .gave: result.iOwe += s.minutes
            case .crossed: break
            }
        }
        return result
    }

    /// Échanges ouverts dont l'échéance tombe dans les `days` prochains jours (ou est passée).
    static func due(_ swaps: [EchSwap], now: Date, days: Int, calendar: Calendar) -> [EchSwap] {
        let today: Date = calendar.startOfDay(for: now)
        let limit: Date = calendar.date(byAdding: .day, value: days + 1, to: today) ?? now
        return swaps.filter { (s: EchSwap) -> Bool in
            guard s.status.isOpen, let due = s.dueDate else { return false }
            return due < limit
        }.sorted { ($0.dueDate ?? now) < ($1.dueDate ?? now) }
    }

    /// La veille de l'échéance à 18 h.
    static func reminderDate(due: Date, calendar: Calendar) -> Date? {
        guard let eve = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: due)) else { return nil }
        return calendar.date(bySettingHour: 18, minute: 0, second: 0, of: eve)
    }

    /// Brouillon à envoyer soi-même à la personne de l'échange.
    static func message(_ swap: EchSwap, calendar: Calendar) -> String {
        let day: String = DonneesText.dayTitle(swap.date, calendar: calendar)
        let length: String = Formatting.duration(minutes: swap.minutes)
        switch swap.direction {
        case .took: return "Salut \(swap.person), j'ai pris ton créneau du \(day) (\(length)). Tu pourras m'en prendre un en retour ?"
        case .gave: return "Salut \(swap.person), tu as pris mon créneau du \(day) (\(length)). Dis-moi quand je peux te le rendre."
        case .crossed: return "Salut \(swap.person), on confirme notre échange du \(day) (\(length)) ?"
        }
    }

    /// Prénoms déjà connus, sans doublon, dans l'ordre donné.
    static func names(_ lists: [[String]]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for name in lists.joined() {
            let clean: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.isEmpty || seen.contains(clean.lowercased()) { continue }
            seen.insert(clean.lowercased())
            result.append(clean)
        }
        return result
    }

    /// Vrai si tu as bossé hors planning une semaine où le planning est connu. Sans planning, rien ne dit que c'était imprévu.
    static func isOffPlan(start: Date, end: Date, shifts: [ShiftFact], calendar: Calendar) -> Bool {
        let week: Date = PlanningRules.weekStart(for: start, calendar: calendar)
        let next: Date = PlanningRules.shiftWeek(week, by: 1, calendar: calendar)
        let work: [ShiftFact] = shifts.filter { $0.activity == .work && $0.start < next && $0.end > week }
        if work.isEmpty { return false }
        return !work.contains { (s: ShiftFact) -> Bool in
            return s.start.addingTimeInterval(-DetectionPlanning.earlyArrival) < end && s.end.addingTimeInterval(DetectionPlanning.earlyArrival) > start
        }
    }

    /// Une personne dépannée, et combien de temps en tout.
    struct Rescue: Identifiable, Equatable {
        let name: String
        let count: Int
        let minutes: Int
        var id: String { return name.lowercased() }
    }

    /// Les plus dépannées d'abord. « Karim » et « karim » sont la même personne, sous son nom le plus récent.
    static func rescues(_ list: [EchReplacement], limit: Int = 5) -> [Rescue] {
        let named: [EchReplacement] = list.sorted { $0.date < $1.date }.filter { !$0.forWhom.trimmingCharacters(in: .whitespaces).isEmpty }
        let groups: [String: [EchReplacement]] = Dictionary(grouping: named) { $0.forWhom.trimmingCharacters(in: .whitespaces).lowercased() }
        let all: [Rescue] = groups.values.map { (items: [EchReplacement]) -> Rescue in
            let name: String = (items.last?.forWhom ?? "").trimmingCharacters(in: .whitespaces)
            return Rescue(name: name, count: items.count, minutes: items.reduce(0) { $0 + $1.minutes })
        }
        return Array(all.sorted { $0.minutes == $1.minutes ? $0.id < $1.id : $0.minutes > $1.minutes }.prefix(limit))
    }

    static func replacementMinutes(_ list: [EchReplacement], in interval: DateInterval) -> Int {
        return list.filter { $0.date >= interval.start && $0.date < interval.end }.reduce(0) { $0 + $1.minutes }
    }
}
