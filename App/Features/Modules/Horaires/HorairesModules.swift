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

    /// Écran d'un module, nil tant qu'il n'est pas construit.
    @MainActor
    static func screen(for id: String) -> AnyView? {
        switch id {
        default: return nil
        }
    }

    static func nudges(facts: AppFacts, active: Set<String>, now: Date, calendar: Calendar) -> [ModuleNudge] {
        return []
    }
}
