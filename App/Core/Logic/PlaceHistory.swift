import Foundation

/// Une session d'un lieu, déjà comptée comme partout ailleurs.
struct PlaceHistoryItem: Equatable, Identifiable {
    let id: UUID
    let start: Date
    let seconds: Int
    /// Fausse : à confirmer. Montrée, jamais additionnée.
    let isCounted: Bool
    /// En cours : dans les totaux comme sur la fiche du lieu, mais pas encore une durée habituelle.
    var isRunning: Bool = false
}

struct PlaceMonth: Equatable, Identifiable {
    let start: Date
    let seconds: Int
    let ids: [UUID]

    var id: Date { return start }
}

struct PlaceWeek: Equatable {
    let start: Date
    let seconds: Int
}

/// Ce que la fiche d'un lieu montre de ses sessions : ses dernières semaines, et tout l'historique mois par mois.
enum PlaceHistory {
    static let weeksShown: Int = 6

    /// Du plus récent au plus ancien.
    static func months(_ items: [PlaceHistoryItem], calendar: Calendar) -> [PlaceMonth] {
        let groups: [Date: [PlaceHistoryItem]] = Dictionary(grouping: items) { (i: PlaceHistoryItem) -> Date in
            return calendar.dateInterval(of: .month, for: i.start)?.start ?? calendar.startOfDay(for: i.start)
        }
        return groups.keys.sorted(by: >).map { (month: Date) -> PlaceMonth in
            let mine: [PlaceHistoryItem] = (groups[month] ?? []).sorted { $0.start > $1.start }
            return PlaceMonth(start: month, seconds: total(mine), ids: mine.map { $0.id })
        }
    }

    /// Les six dernières semaines, celle-ci comprise. Vide si une seule a des heures : une barre seule n'apprend rien.
    static func weeks(_ items: [PlaceHistoryItem], now: Date, calendar: Calendar) -> [PlaceWeek] {
        let current: Date = ContractHoursBalance.weekStart(of: now, calendar: calendar)
        let all: [PlaceWeek] = (0..<weeksShown).reversed().map { (back: Int) -> PlaceWeek in
            let start: Date = ContractHoursBalance.addDays(-7 * back, to: current, calendar: calendar)
            let end: Date = ContractHoursBalance.addDays(7, to: start, calendar: calendar)
            return PlaceWeek(start: start, seconds: total(items.filter { $0.start >= start && $0.start < end }))
        }
        // Un lieu récent ne traîne pas de semaines vides devant lui.
        let known: [PlaceWeek] = Array(all.drop(while: { $0.seconds == 0 }))
        return known.filter({ $0.seconds > 0 }).count > 1 ? known : []
    }

    /// La durée habituelle des autres sessions du lieu, à cinq minutes près. Rien avant trois : ce serait du hasard.
    static func usualSeconds(_ items: [PlaceHistoryItem], besides id: UUID) -> Int? {
        let others: [Int] = items.filter { $0.isCounted && !$0.isRunning && $0.id != id && $0.seconds > 0 }
            .sorted { $0.start > $1.start }.prefix(12).map { $0.seconds }.sorted()
        guard others.count >= 3 else { return nil }
        let half: Int = others.count / 2
        let middle: Int = others.count % 2 == 1 ? others[half] : (others[half - 1] + others[half]) / 2
        return Int((Double(middle) / 300).rounded()) * 300
    }

    private static func total(_ items: [PlaceHistoryItem]) -> Int {
        return items.filter { $0.isCounted }.reduce(0) { $0 + $1.seconds }
    }
}
