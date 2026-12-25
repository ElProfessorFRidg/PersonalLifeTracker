import Foundation

/// « Rejouer ma journée » s'ouvre sur une journée où il y a quelque chose à rejouer.
enum ReplayRules {
    /// Aujourd'hui si une session le touche, sinon le jour de la dernière session, sinon aujourd'hui.
    static func openingDay(sessions: [(start: Date, end: Date?)], now: Date, calendar: Calendar) -> Date {
        let today: Date = calendar.startOfDay(for: now)
        let past: [(start: Date, end: Date?)] = sessions.filter { $0.start <= now }
        if past.contains(where: { ($0.end ?? now) > today }) { return now }
        guard let last = past.max(by: { $0.start < $1.start }) else { return now }
        return last.start
    }

    /// « Suivant » : l'événement d'après, puis la fin de la journée. À la fin, retour au premier.
    static func next(after cursor: Double, events: [Double], lastHour: Double) -> Double {
        if let next = events.first(where: { $0 > cursor + 0.001 }) { return next }
        if cursor < lastHour - 0.001 { return lastHour }
        return events.first ?? lastHour
    }

    /// Le jour d'avant ou d'après où il s'est passé quelque chose. Aujourd'hui compte toujours.
    static func neighbour(of day: Date, step: Int, starts: [Date], now: Date, calendar: Calendar) -> Date? {
        let here: Date = calendar.startOfDay(for: day)
        let today: Date = calendar.startOfDay(for: now)
        var days: Set<Date> = Set(starts.filter { $0 <= now }.map { calendar.startOfDay(for: $0) })
        days.insert(today)
        return step < 0 ? days.filter { $0 < here }.max() : days.filter { $0 > here }.min()
    }
}
