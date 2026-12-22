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

    static func replacementMinutes(_ list: [EchReplacement], in interval: DateInterval) -> Int {
        return list.filter { $0.date >= interval.start && $0.date < interval.end }.reduce(0) { $0 + $1.minutes }
    }
}
