import SwiftUI

/// Échanges et disponibilités : point d'entrée unique des modules de ce groupe.
enum EchangesModules: ModuleGroup {
    static let ids: [String] = [
        "replacements",
        "shift_swaps",
        "team_swaps",
        "plan_proposals",
        "availability_planner",
        "last_minute_offer",
        "calendar_constraints",
        "share_import"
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
