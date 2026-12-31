import Foundation

/// Le taf passé qui attend une réponse, par semaine (clé : le lundi). Le même compte que l'onglet Planning, pour les autres écrans.
enum HoursWaiting {
    static func byWeek(facts: AppFacts, from first: Date, count: Int, now: Date, calendar: Calendar,
                       defaults: UserDefaults = UserDefaults.standard) -> [Date: Int] {
        let weeks: [PlanningWeekSummary] = summaries(facts: facts, from: first, count: count, now: now, calendar: calendar, defaults: defaults)
        return Dictionary(uniqueKeysWithValues: weeks.map { ($0.week.start, $0.waitingMinutes) })
    }

    /// Le créneau de ce moment, sans session, sauf si tu as dit que t'y étais pas.
    static func unclocked(facts: AppFacts, now: Date, calendar: Calendar, defaults: UserDefaults = UserDefaults.standard) -> ShiftFact? {
        let refused: Data = defaults.data(forKey: PlannedWorkDismissals.key) ?? Data()
        return facts.unclocked(at: now, skipped: Set(PlannedWorkDismissals.decode(refused).keys), calendar: calendar)
    }

    /// Les mêmes données, avec le créneau de ce moment comme s'il était pointé : pour dire l'heure de fin, jamais pour compter des heures.
    static func asClocked(_ facts: AppFacts, now: Date, calendar: Calendar, defaults: UserDefaults = UserDefaults.standard) -> AppFacts {
        guard let shift = unclocked(facts: facts, now: now, calendar: calendar, defaults: defaults) else { return facts }
        return facts.clocked(shift)
    }

    /// Les mêmes heures, jour par jour : pour les barres de Stats et de Mon contrat.
    static func byDay(facts: AppFacts, in interval: DateInterval, now: Date, calendar: Calendar, defaults: UserDefaults = UserDefaults.standard) -> [Date: Int] {
        let first: Date = PlanningRules.weekStart(for: interval.start, calendar: calendar)
        let days: Int = calendar.dateComponents([.day], from: first, to: interval.end).day ?? 7
        let weeks: [PlanningWeekSummary] = summaries(facts: facts, from: first, count: max(1, (days + 6) / 7), now: now, calendar: calendar, defaults: defaults)
        return weeks.reduce(into: [:]) { (all: inout [Date: Int], week: PlanningWeekSummary) in all.merge(week.waitingByDay(now)) { $0 + $1 } }
    }

    private static func summaries(facts: AppFacts, from first: Date, count: Int, now: Date, calendar: Calendar, defaults: UserDefaults) -> [PlanningWeekSummary] {
        let refused: Data = defaults.data(forKey: PlannedWorkDismissals.key) ?? Data()
        return PlanningHorizon.weeks(
            from: first, count: count, facts: facts, classes: [], visits: { (_: UUID) -> [PlaceVisitObservation] in [] },
            skipped: Set(PlannedWorkDismissals.decode(refused).keys), ignoredConflicts: [], now: now, calendar: calendar)
    }
}
