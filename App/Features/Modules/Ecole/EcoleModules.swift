import SwiftUI

/// École et journal : point d'entrée unique des modules de ce groupe.
enum EcoleModules: ModuleGroup {
    static let ids: [String] = [
        "school_calendar",
        "exam_mode",
        "study_slots",
        "short_night",
        "notes",
        "breaks",
        "travel_departure",
        "school_timetable",
        "exam_budget",
        "class_work_tradeoff"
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
