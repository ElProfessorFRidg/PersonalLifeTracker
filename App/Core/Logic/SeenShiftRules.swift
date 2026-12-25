import Foundation

/// Créneau passé où la position t'a vu au taf, sans session : il est fait, avec tes heures d'arrivée et de départ. Pur.
enum SeenShiftRules {
    static let memoryDays: Int = 31
    /// Encore sur place il y a un instant : le départ n'est pas sûr.
    static let settleDelay: TimeInterval = 15 * 60

    struct Found: Equatable {
        let shift: ShiftFact
        let hours: DateInterval
    }

    /// `handled` : créneaux qui ont déjà eu une session. Supprimée par toi, elle ne revient jamais toute seule.
    /// `refused` : clés de `PlannedWorkDismissals`.
    static func found(facts: AppFacts, visits: (UUID) -> [PlaceVisitObservation], handled: Set<UUID>, refused: Set<String>, now: Date,
                      calendar: Calendar) -> [Found] {
        let oldest: Date = now.addingTimeInterval(-Double(memoryDays) * 86_400)
        let busy: BusyTimes = times(facts.sessions, now: now)
        return facts.shifts.compactMap { (s: ShiftFact) -> Found? in
            guard s.activity == .work, s.end > s.start, s.end <= now, s.start >= oldest, !handled.contains(s.id), let place = s.placeID,
                  !busy.touches(start: s.start, end: s.end), !PlanningWeekRules.isOnLeave(s, leaves: facts.leaves, calendar: calendar),
                  !refused.contains(PlannedWorkDismissals.id(shift: s.id, start: s.start, end: s.end)),
                  let hours = PlanningWeekLines.seen(start: s.start, end: s.end, visits: visits(place)),
                  hours.end.addingTimeInterval(settleDelay) <= now,
                  DetectionPlanning.follows(start: hours.start, end: hours.end, slot: s),
                  !busy.touches(start: hours.start, end: hours.end) else { return nil }
            return Found(shift: s, hours: hours)
        }
    }

    /// Créneaux qui ont une session en ce moment.
    static func covered(facts: AppFacts, now: Date) -> Set<UUID> {
        let busy: BusyTimes = times(facts.sessions, now: now)
        return Set(facts.shifts.filter { $0.activity == .work && $0.start <= now && busy.touches(start: $0.start, end: $0.end) }.map { $0.id })
    }

    private static func times(_ sessions: [SessionFact], now: Date) -> BusyTimes {
        return BusyTimes(sessions.map { (start: $0.start, end: $0.end ?? now) })
    }
}

extension PlanningWeekLine {
    /// Les heures notées par « Fait » : celles où l'on t'a vu si elles vont avec le créneau, sinon celles prévues.
    var doneHours: DateInterval? {
        guard let end = end, end > start else { return nil }
        let slot: ShiftFact = ShiftFact(start: start, end: end, activity: activity)
        if let seen = seen, DetectionPlanning.follows(start: seen.start, end: seen.end, slot: slot) { return seen }
        return DateInterval(start: start, end: end)
    }
}
