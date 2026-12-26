import Foundation

/// Une session déjà confirmée : ce qui a été vu, et ce qui a été retenu.
struct PastHours: Equatable {
    let start: Date
    let end: Date
    let chosenStart: Date?
    let chosenEnd: Date?
}

/// Après trois réponses identiques au même endroit, la même heure est proposée en premier (scénario BN). Rien n'est appliqué sans réponse. Pur.
enum UsualHours {
    static let needed: Int = 3
    /// Une arrivée à 20 min près est « la même » qu'avant.
    static let closeMinutes: Int = 20

    /// Heures à proposer, nil si aucune habitude ne tranche une heure en doute.
    static func slot(start: Date, end: Date, history: [PastHours], calendar: Calendar) -> ShiftFact? {
        let starts: [(exact: Date, chosen: Date)] = history.compactMap { (h: PastHours) in h.chosenStart.map { (exact: h.start, chosen: $0) } }
        let ends: [(exact: Date, chosen: Date)] = history.compactMap { (h: PastHours) in h.chosenEnd.map { (exact: h.end, chosen: $0) } }
        let usualStart: Date? = usual(for: start, answers: starts, calendar: calendar)
        let usualEnd: Date? = usual(for: end, answers: ends, calendar: calendar)
        if usualStart == nil && usualEnd == nil { return nil }
        guard let from = SessionDurations.resolvedBound(exact: start, chosen: usualStart, calendar: calendar),
              let to = SessionDurations.resolvedBound(exact: end, chosen: usualEnd, calendar: calendar), to > from else { return nil }
        return ShiftFact(start: from, end: to)
    }

    /// Les trois dernières réponses pour une heure en doute proche de celle-ci, si elles disent toutes la même chose.
    private static func usual(for exact: Date, answers: [(exact: Date, chosen: Date)], calendar: Calendar) -> Date? {
        if SessionDurations.doubtChoices(for: exact, calendar: calendar) == nil { return nil }
        let minute: Int = SessionDurations.minuteOfDay(exact, calendar: calendar)
        let close: [(exact: Date, chosen: Date)] = answers
            .filter { (a: (exact: Date, chosen: Date)) -> Bool in
                return a.exact < exact && SessionDurations.doubtChoices(for: a.exact, calendar: calendar) != nil
                    && abs(SessionDurations.minuteOfDay(a.exact, calendar: calendar) - minute) <= closeMinutes
            }
            .sorted { $0.exact > $1.exact }
        let last: [(exact: Date, chosen: Date)] = Array(close.prefix(needed))
        guard last.count == needed, let first = last.first, !last.contains(where: { $0.chosen == $0.exact }) else { return nil }
        let clock: Int = SessionDurations.minuteOfDay(first.chosen, calendar: calendar)
        guard last.allSatisfy({ SessionDurations.minuteOfDay($0.chosen, calendar: calendar) == clock }) else { return nil }
        let midnight: Date = calendar.startOfDay(for: exact)
        // Une arrivée à 23:38 comptée minuit tombe le lendemain.
        let day: Date = clock + 720 < minute ? (calendar.date(byAdding: .day, value: 1, to: midnight) ?? midnight) : midnight
        return calendar.date(bySettingHour: clock / 60, minute: clock % 60, second: 0, of: day)
    }
}
