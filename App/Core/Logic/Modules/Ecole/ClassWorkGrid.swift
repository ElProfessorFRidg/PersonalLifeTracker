import Foundation

/// Quatre semaines d'un coup d'œil : cours, taf, et là où ça coince. Pur.
struct ClassWorkDay: Equatable, Identifiable {
    let day: Date
    let hasClass: Bool
    let hasWork: Bool
    let isClash: Bool
    let isPast: Bool
    var id: Date { return day }
}

enum ClassWorkGrid {
    static let weeks: Int = 4

    /// Du lundi de cette semaine à quatre semaines plus loin.
    static func days(shifts: [ShiftFact], classes: [ClassSlot], clashes: [ClassWorkConflict], now: Date, calendar: Calendar) -> [[ClassWorkDay]] {
        let monday: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        let today: Date = calendar.startOfDay(for: now)
        let studied: Set<Date> = Set(classes.map { calendar.startOfDay(for: $0.start) })
        let worked: Set<Date> = Set(shifts.filter { $0.activity == .work }.map { calendar.startOfDay(for: $0.start) })
        let stuck: Set<Date> = Set(clashes.map { calendar.startOfDay(for: $0.shift.start) })
        return (0..<weeks).map { (week: Int) -> [ClassWorkDay] in
            return (0..<7).compactMap { (index: Int) -> ClassWorkDay? in
                guard let date = calendar.date(byAdding: .day, value: week * 7 + index, to: monday) else { return nil }
                let day: Date = calendar.startOfDay(for: date)
                return ClassWorkDay(day: day, hasClass: studied.contains(day), hasWork: worked.contains(day), isClash: stuck.contains(day), isPast: day < today)
            }
        }
    }

    static func summary(_ grid: [[ClassWorkDay]]) -> String {
        let days: [ClassWorkDay] = grid.flatMap { $0 }.filter { !$0.isPast }
        let both: Int = days.filter { $0.hasClass && $0.hasWork }.count
        return "\(DonneesText.plural(days.filter { $0.hasClass }.count, "jour de cours", "jours de cours")), "
            + "\(DonneesText.plural(days.filter { $0.hasWork }.count, "jour de taf", "jours de taf")), \(both) avec les deux"
    }
}
