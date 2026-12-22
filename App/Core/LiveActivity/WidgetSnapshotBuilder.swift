import Foundation

/// Construit l'instantané des widgets à partir des données de l'app. Pur.
enum WidgetSnapshotBuilder {
    static let maximumSlots: Int = 8
    /// Arriver jusqu'à 90 min avant le début prévu compte encore pour ce créneau.
    static let earlyArrival: TimeInterval = 90 * 60

    static func build(facts: AppFacts, moduleEnabled: Bool, showPlace: Bool, now: Date, calendar: Calendar) -> WidgetSnapshot {
        let week: DateInterval = FactPeriods.week(now, calendar: calendar)
        let inputs: [DaySessionInput] = facts.sessions
            .filter { !$0.isRunning }
            .map { (s: SessionFact) -> DaySessionInput in
                return DaySessionInput(id: s.id, start: s.start, end: s.end, activity: s.activity,
                                       chosenStart: s.chosenStart, chosenEnd: s.chosenEnd, unpaid: s.unpaid)
            }
        let days: [WidgetSnapshot.Day] = FactPeriods.days(in: week, calendar: calendar).map { (day: Date) -> WidgetSnapshot.Day in
            let work: ActivityDayTotal = DaySummary.total(activity: .work, day: day, inputs: inputs, base: facts.base,
                                                          now: now, calendar: calendar)
            let study: ActivityDayTotal = DaySummary.total(activity: .education, day: day, inputs: inputs, base: facts.base,
                                                           now: now, calendar: calendar)
            return WidgetSnapshot.Day(date: day, workMinutes: work.seconds / 60, studyMinutes: study.seconds / 60)
        }
        var running: WidgetSnapshot.Running? = nil
        if let s = facts.running {
            running = WidgetSnapshot.Running(id: s.id, activityRaw: s.activity.rawValue, placeName: showPlace ? s.placeName : nil,
                                             start: s.start, plannedEnd: plannedEnd(for: s, shifts: facts.shifts))
        }
        let upcoming: [WidgetSnapshot.Slot] = facts.shifts
            .filter { $0.start > now }
            .sorted { $0.start < $1.start }
            .prefix(maximumSlots)
            .map { WidgetSnapshot.Slot(start: $0.start, end: $0.end, activityRaw: $0.activity.rawValue) }
        return WidgetSnapshot(generatedAt: now, moduleEnabled: moduleEnabled, running: running,
                              weekStart: week.start, weekEnd: week.end, days: days, upcoming: upcoming)
    }

    /// Fin du créneau prévu qui correspond à la session (même activité, début le plus proche). nil si aucun : on n'invente pas de fin.
    static func plannedEnd(for session: SessionFact, shifts: [ShiftFact]) -> Date? {
        return shifts
            .filter { (s: ShiftFact) -> Bool in
                return s.activity == session.activity
                    && session.start >= s.start.addingTimeInterval(-earlyArrival)
                    && session.start < s.end
            }
            .min(by: { abs($0.start.timeIntervalSince(session.start)) < abs($1.start.timeIntervalSince(session.start)) })?
            .end
    }
}
