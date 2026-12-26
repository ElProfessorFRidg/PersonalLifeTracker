import Foundation

/// Anciens plannings : où s'ouvrir. Pur.
enum HorArchiveRules {
    /// Le dernier mois qui a une semaine finie à montrer, 0 pour celui-ci, -1 pour le précédent. Nil : rien derrière toi.
    static func lastMonth(facts: AppFacts, before limit: Date, now: Date, calendar: Calendar) -> Int? {
        let planned: Date? = facts.shifts.lazy.map { $0.start }.filter { $0 < limit }.max()
        let done: Date? = facts.sessions.lazy.filter { $0.activity == .work }.map { $0.start }.filter { $0 < limit }.max()
        guard let last = [planned, done].compactMap({ $0 }).max() else { return nil }
        let from: DateComponents = calendar.dateComponents([.year, .month], from: last)
        let to: DateComponents = calendar.dateComponents([.year, .month], from: now)
        return ((from.year ?? 0) - (to.year ?? 0)) * 12 + (from.month ?? 0) - (to.month ?? 0)
    }
}
