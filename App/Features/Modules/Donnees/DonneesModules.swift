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
        case "data_trust": return AnyView(DataTrustView())
        case "reliability_center": return AnyView(ReliabilityCenterView())
        case "break_in": return AnyView(BreakInView())
        case "folder_backup": return AnyView(FolderBackupView())
        case "privacy_shield": return AnyView(PrivacyShieldView())
        case "biometric_lock": return AnyView(BiometricLockView())
        case "icloud": return AnyView(ICloudView())
        case "tamper_log": return AnyView(TamperLogView())
        case "proof_pack": return AnyView(ProofPackView())
        case "backup_signals": return AnyView(SignalsGuideView(isNFC: false))
        case "nfc": return AnyView(SignalsGuideView(isNFC: true))
        case "glossary": return AnyView(GlossaryView())
        case "ask_assistant": return AnyView(AskView())
        case "voice_corrections": return AnyView(VoiceCorrectionsView())
        default: return nil
        }
    }

    static func nudges(facts: AppFacts, active: Set<String>, now: Date, calendar: Calendar) -> [ModuleNudge] {
        let backup: BackupNudgeState = BackupNudgeState(hasFolder: FolderBackupService.hasFolder, lastSuccess: FolderBackupService.lastSuccess)
        return DonneesNudges.all(facts: facts, active: active, backup: backup, now: now, calendar: calendar)
    }
}
