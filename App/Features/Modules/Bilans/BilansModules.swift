import SwiftUI

/// Bilans : point d'entrée unique des modules de ce groupe.
enum BilansModules: ModuleGroup {
    static let ids: [String] = [
        "recaps",
        "regularity",
        "heatmap",
        "self_compare",
        "weekend_preview",
        "weekly_balance",
        "return_recap",
        "holiday_outlook",
        "day_replay",
        "search",
        "place_memos"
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
