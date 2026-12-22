import SwiftUI

/// Au quotidien : point d'entrée unique des modules de ce groupe.
enum QuotidienModules: ModuleGroup {
    static let ids: [String] = [
        "now_card",
        "morning_brief",
        "smart_notifications",
        "day_assistant",
        "rough_day",
        "focus",
        "end_of_day_countdown",
        "departure_checklist",
        "badge_reminder",
        "going_home",
        "delay_log",
        "vacation_mode",
        "vacation_prep",
        "travel_calibration"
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
