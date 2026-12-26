import SwiftUI

/// Planning avancé : point d'entrée unique des modules de ce groupe.
enum HorairesModules: ModuleGroup {
    static let ids: [String] = [
        "blocked_periods",
        "pattern_detection",
        "schedule_archive",
        "schedule_rotation",
        "planning_diff",
        "notice_check",
        "end_prediction",
        "load_forecast",
        "low_period_alert"
    ]

    @MainActor
    static func screen(for id: String) -> AnyView? {
        switch id {
        case "blocked_periods": return AnyView(HorBlockedView())
        case "pattern_detection": return AnyView(HorPatternView())
        case "schedule_archive": return AnyView(HorArchiveView())
        case "schedule_rotation": return AnyView(HorRotationView())
        case "planning_diff": return AnyView(HorDiffView())
        case "notice_check": return AnyView(HorNoticeView())
        case "end_prediction": return AnyView(HorEndView())
        case "load_forecast": return AnyView(HorLoadView())
        case "low_period_alert": return AnyView(HorLowView())
        default: return nil
        }
    }

    /// Lit les fichiers du groupe (blocages, instantané) seulement pour les modules actifs.
    static func nudges(facts: AppFacts, active: Set<String>, now: Date, calendar: Calendar) -> [ModuleNudge] {
        var result: [ModuleNudge] = []
        let blocks: [HorBlock] = HorStores.activeBlocks(active.contains("blocked_periods"))
        if let n = blockedNudge(blocks, facts: facts, now: now, calendar: calendar) { result.append(n) }
        if active.contains("planning_diff"), let stored = HorStores.snapshot.load(defaultValue: nil),
           let n = diffNudge(stored, facts: facts, now: now, calendar: calendar) { result.append(n) }
        if active.contains("load_forecast"), let n = loadNudge(facts: facts, now: now, calendar: calendar) { result.append(n) }
        if active.contains("low_period_alert"), let n = lowNudge(blocks, facts: facts, now: now, calendar: calendar) { result.append(n) }
        return result
    }

    static func blockedNudge(_ blocks: [HorBlock], facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        let limit: Date = now.addingTimeInterval(14 * 86_400)
        let hit: [ShiftFact] = HorBlockedRules.conflicts(blocks, shifts: facts.withoutLeaveShifts(calendar: calendar).shifts, now: now, calendar: calendar).filter { $0.start < limit }
        guard let first = hit.first else { return nil }
        return ModuleNudge(id: "blocked_periods-\(first.id.uuidString)", moduleID: "blocked_periods", priority: 70,
                           symbol: "calendar.badge.exclamationmark", tone: .danger, title: "Créneau pendant un blocage",
                           message: "\(DonneesText.dayTitle(first.start, calendar: calendar)) : tu avais bloqué ce moment.")
    }

    static func diffNudge(_ stored: HorSnapshot, facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        let current: HorSnapshot = HorDiffRules.current(shifts: facts.shifts, now: now, calendar: calendar)
        let limit: Date = now.addingTimeInterval(48 * 3600)
        let soon: [HorChange] = HorDiffRules.changes(previous: stored, current: current, now: now, calendar: calendar)
            .filter { $0.date > now && $0.date < limit }
        guard let first = soon.first else { return nil }
        return ModuleNudge(id: "planning_diff-\(Int(first.date.timeIntervalSince1970))", moduleID: "planning_diff", priority: 100,
                           symbol: "arrow.left.arrow.right", title: "Ton planning a changé",
                           message: HorDiffRules.describe(first, calendar: calendar))
    }

    static func loadNudge(facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        let monday: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: now, calendar: calendar), by: 1, calendar: calendar)
        // En congé, le créneau reste au planning mais tu n'y vas pas.
        let shifts: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts
        let total: Int = HorLoadRules.load(shifts: shifts, monday: monday, calendar: calendar).total
        let average: Int? = HorLoadRules.average(shifts: shifts, before: monday, calendar: calendar)
        let maxHours: Int = UserDefaults.standard.integer(forKey: "plt.load_forecast.maxHours")
        guard total > 0, HorLoadRules.isHeavy(total: total, average: average, maximum: maxHours > 0 ? maxHours * 60 : nil) else { return nil }
        return ModuleNudge(id: "load_forecast-\(Int(monday.timeIntervalSince1970))", moduleID: "load_forecast", priority: 40,
                           symbol: "gauge.with.dots.needle.67percent", title: "Semaine prochaine chargée",
                           message: "\(Formatting.duration(minutes: total)) prévues.")
    }

    static func lowNudge(_ blocks: [HorBlock], facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        let monday: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: now, calendar: calendar), by: 1, calendar: calendar)
        let weeks: [HorLowWeek] = HorLowRules.weeks(facts: facts, blocks: blocks, from: monday, count: 3, calendar: calendar)
        guard let low = weeks.first(where: { $0.hasPlanning && $0.shortfallMinutes >= 120 }) else { return nil }
        return ModuleNudge(id: "low_period_alert-\(Int(low.monday.timeIntervalSince1970))", moduleID: "low_period_alert", priority: 40,
                           symbol: "chart.line.downtrend.xyaxis", title: "Semaine creuse en vue",
                           message: "\(DonneesText.weekTitle(low.monday, calendar: calendar)) : il manquerait \(Formatting.duration(minutes: low.shortfallMinutes)).")
    }
}
