import Foundation

/// Réponses en un geste pour une session à confirmer : heures pleines ou heure exacte. Logique pure.
struct SessionQuickAnswer: Equatable, Identifiable {
    enum Kind: String, Equatable {
        case fullHours
        case exact
        /// Heures du créneau prévu qui correspond à la session.
        case planned
        /// Les mêmes heures que tes trois dernières réponses.
        case usual
    }

    let kind: Kind
    let chosenStart: Date
    let chosenEnd: Date
    let seconds: Int

    var id: String { return kind.rawValue }
    var title: String {
        switch kind {
        case .fullHours: return "Heures pleines"
        case .exact: return "Heure exacte"
        case .planned: return "Planning"
        case .usual: return "D'habitude"
        }
    }

    /// Heures pleines d'abord. Une seule réponse quand les deux donnent la même durée aux mêmes heures.
    static func options(start: Date, end: Date, calendar: Calendar) -> [SessionQuickAnswer] {
        let exact: SessionQuickAnswer = SessionQuickAnswer(kind: .exact, chosenStart: start, chosenEnd: end,
                                                           seconds: SessionDurations.exactSeconds(start: start, end: end))
        let from: Date = nearestHour(start, calendar: calendar)
        var to: Date = nearestHour(end, calendar: calendar)
        // Une vraie présence ne tombe jamais à zéro : on prend l'heure pleine suivante.
        if to <= from { to = from.addingTimeInterval(3600) }
        if from == start && to == end { return [exact] }
        let full: SessionQuickAnswer = SessionQuickAnswer(kind: .fullHours, chosenStart: from, chosenEnd: to,
                                                          seconds: SessionDurations.exactSeconds(start: from, end: to))
        return [full, exact]
    }

    /// Hors zone de doute, l'arrondi habituel. Dans la zone de doute, la plus proche, la suivante à égalité.
    private static func nearestHour(_ date: Date, calendar: Calendar) -> Date {
        if case .rounded(let hour) = SessionDurations.normalizedBound(date, calendar: calendar) { return hour }
        guard let choices = SessionDurations.doubtChoices(for: date, calendar: calendar) else { return date }
        let before: TimeInterval = date.timeIntervalSince(choices.floor)
        return before < 1800 ? choices.floor : choices.ceil
    }
}
