import Foundation

/// Le dernier contrat est terminé, aucun autre ne court et plus aucun taf n'est prévu. Pur.
struct FinishedContract: Equatable {
    /// Combien de jours l'Accueil en parle.
    static let farewellDays: Int = 4

    let days: Int
    /// Taf fait pendant ce contrat.
    let minutes: Int

    static func last(_ facts: AppFacts, now: Date, calendar: Calendar) -> FinishedContract? {
        let today: Date = calendar.startOfDay(for: now)
        guard facts.running == nil, let contract = facts.contracts.filter({ $0.end != nil }).max(by: { ($0.end ?? $0.start) < ($1.end ?? $1.start) }), let end = contract.end,
              !facts.contracts.contains(where: { (one: ContractFact) -> Bool in one.end.map { calendar.startOfDay(for: $0) >= today } ?? true }),
              !facts.shifts.contains(where: { $0.activity == .work && $0.end > now }),
              // Encore des heures après la fin : la carte « contrat renouvelé ? » s'en charge.
              !facts.sessions.contains(where: { $0.activity == .work && calendar.startOfDay(for: $0.start) > calendar.startOfDay(for: end) }),
              let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: end), to: today).day else { return nil }
        let span: DateInterval = DateInterval(start: min(contract.start, end), end: max(now, end))
        return FinishedContract(days: days, minutes: facts.minutes(in: span, activity: .work, now: now, calendar: calendar))
    }
}
