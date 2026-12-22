import SwiftUI

/// Contrat et parcours : point d'entrée unique des modules de ce groupe.
enum ContratModules: ModuleGroup {
    static let ids: [String] = [
        "multi_employer",
        "contract_journal",
        "contract_check",
        "internship_log",
        "interview_prep",
        "experience_log",
        "work_contacts",
        "extra_time",
        "multi_site",
        "rest_alert",
        "age_rules",
        "constraint_counters"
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
