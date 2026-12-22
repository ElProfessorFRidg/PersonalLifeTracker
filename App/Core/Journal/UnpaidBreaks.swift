import Foundation

/// Pauses non payées de chaque session, d'après le réglage « Pause payée ». Une seule source pour les stats, la paie et les écrans.
enum UnpaidBreaks {
    static func bySession(store: BreakStore = BreakStore.shared,
                          settings: BreakSettingsStore = BreakSettingsStore.shared) -> [UUID: [BreakInterval]] {
        if settings.isPaid { return [:] }
        var result: [UUID: [BreakInterval]] = [:]
        for r in store.records { result[r.sessionUID, default: []].append(r.interval) }
        return result
    }

    static func intervals(for sessionUID: UUID) -> [BreakInterval] {
        if BreakSettingsStore.shared.isPaid { return [] }
        return BreakStore.shared.breaks(for: sessionUID).map { $0.interval }
    }
}

extension WorkSession {
    /// Temps compté de la session, pauses non payées retirées. En cours : l'exact jusqu'à `now`.
    func worked(base: CalculationBase, now: Date) -> (seconds: Int, isProvisional: Bool) {
        return SessionDurations.worked(base: base, start: startDate, end: endDate, chosenStart: chosenStart, chosenEnd: chosenEnd,
                                       unpaid: UnpaidBreaks.intervals(for: uid), now: now, calendar: calendar)
    }
}
