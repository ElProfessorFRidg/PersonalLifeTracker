import Foundation

/// Le taf passé qui attend une réponse, par semaine (clé : le lundi). Le même compte que l'onglet Planning, pour les autres écrans.
enum HoursWaiting {
    static func byWeek(facts: AppFacts, from first: Date, count: Int, now: Date, calendar: Calendar,
                       defaults: UserDefaults = UserDefaults.standard) -> [Date: Int] {
        let refused: Data = defaults.data(forKey: PlannedWorkDismissals.key) ?? Data()
        let weeks: [PlanningWeekSummary] = PlanningHorizon.weeks(
            from: first, count: count, facts: facts, classes: [], visits: { (_: UUID) -> [PlaceVisitObservation] in [] },
            skipped: Set(PlannedWorkDismissals.decode(refused).keys), ignoredConflicts: [], now: now, calendar: calendar)
        return Dictionary(uniqueKeysWithValues: weeks.map { ($0.week.start, $0.waitingMinutes) })
    }
}
