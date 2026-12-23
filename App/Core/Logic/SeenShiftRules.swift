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
        return facts.shifts.compactMap { (s: ShiftFact) -> Found? in
            guard s.activity == .work, s.end > s.start, s.end <= now, s.start >= oldest, !handled.contains(s.id), let place = s.placeID,
                  !hasSession(s, facts.sessions, now: now), !PlanningWeekRules.isOnLeave(s, leaves: facts.leaves, calendar: calendar),
                  !refused.contains(PlannedWorkDismissals.id(shift: s.id, start: s.start, end: s.end)),
                  let hours = PlanningWeekLines.seen(start: s.start, end: s.end, visits: visits(place)),
                  hours.end.addingTimeInterval(settleDelay) <= now,
                  DetectionPlanning.follows(start: hours.start, end: hours.end, slot: s),
                  !facts.sessions.contains(where: { $0.start < hours.end && ($0.end ?? now) > hours.start }) else { return nil }
            return Found(shift: s, hours: hours)
        }
    }

    /// Créneaux qui ont une session en ce moment.
    static func covered(facts: AppFacts, now: Date) -> Set<UUID> {
        return Set(facts.shifts.filter { $0.activity == .work && $0.start <= now && hasSession($0, facts.sessions, now: now) }.map { $0.id })
    }

    private static func hasSession(_ shift: ShiftFact, _ sessions: [SessionFact], now: Date) -> Bool {
        return sessions.contains(where: { $0.start < shift.end && ($0.end ?? now) > shift.start })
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
