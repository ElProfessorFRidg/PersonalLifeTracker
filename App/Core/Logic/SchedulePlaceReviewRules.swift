import Foundation

/// Au taf sans créneau prévu : quoi signaler. Confirmer ce qui suit le planning, c'est `DetectionPlanning`.
enum SchedulePlaceReviewRules {
    /// Une présence hors planning ne se signale qu'à partir d'une heure.
    static let unplannedSeconds: TimeInterval = 3600
    /// Au-delà de 7 jours, on ne revient plus dessus.
    static let reviewDays: Int = 7

    /// Créneaux de taf qui concernent ce lieu : rattachés à lui, ou à un employeur dont le contrat cite ce lieu,
    /// ou sans lieu connu quand c'est le seul lieu de taf.
    static func shifts(for placeUID: UUID, among shifts: [SchedulePlaceShift], workplaces: Set<UUID>,
                       employerPlaces: [UUID: Set<UUID>]) -> [SchedulePlaceShift] {
        return shifts.filter { (s: SchedulePlaceShift) -> Bool in
            if let assigned = s.placeUID, workplaces.contains(assigned) || assigned == placeUID { return assigned == placeUID }
            if let employer = s.employerUID, let known = employerPlaces[employer], !known.isDisjoint(with: workplaces) {
                return known.contains(placeUID)
            }
            return workplaces.subtracting([placeUID]).isEmpty
        }
    }

    /// Vrai si la semaine a un planning et que rien n'y est prévu pendant cette présence.
    /// Sans planning cette semaine-là, on n'invente rien (section 91).
    static func isUnplanned(start: Date, end: Date, shifts: [SchedulePlaceShift], calendar: Calendar) -> Bool {
        if end.timeIntervalSince(start) < unplannedSeconds { return false }
        let week: Date = PlanningRules.weekStart(for: start, calendar: calendar)
        let next: Date = PlanningRules.shiftWeek(week, by: 1, calendar: calendar)
        let hasPlanning: Bool = shifts.contains(where: { (s: SchedulePlaceShift) -> Bool in return s.start < next && s.end > week })
        let touches: Bool = shifts.contains(where: { (s: SchedulePlaceShift) -> Bool in return s.start < end && s.end > start })
        return hasPlanning && !touches
    }

    /// Heures proposées pour le créneau à ajouter, aux 5 minutes près.
    static func rounded(_ date: Date) -> Date {
        return Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 300).rounded() * 300)
    }
}
