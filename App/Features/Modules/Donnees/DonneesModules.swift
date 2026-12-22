import SwiftUI

/// Données et sécurité : point d'entrée unique des modules de ce groupe.
enum DonneesModules: ModuleGroup {
    static let ids: [String] = [
        "data_trust",
        "reliability_center",
        "break_in",
        "folder_backup",
        "privacy_shield",
        "biometric_lock",
        "icloud",
        "tamper_log",
        "proof_pack",
        "backup_signals",
        "nfc",
        "glossary",
        "ask_assistant",
        "voice_corrections"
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
