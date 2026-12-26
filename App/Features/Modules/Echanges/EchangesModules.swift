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
        "share_import",
        "meet_up"
    ]

    @MainActor
    static func screen(for id: String) -> AnyView? {
        switch id {
        case "replacements": return AnyView(EchReplacementView())
        case "shift_swaps": return AnyView(EchSwapView())
        case "team_swaps": return AnyView(EchTeamView())
        case "plan_proposals": return AnyView(EchProposalView())
        case "availability_planner": return AnyView(EchAvailabilityView())
        case "last_minute_offer": return AnyView(EchOfferView())
        case "calendar_constraints": return AnyView(EchCalendarView())
        case "share_import": return AnyView(EchShareImportView())
        case "meet_up": return AnyView(MeetUpView())
        default: return nil
        }
    }

    static func nudges(facts: AppFacts, active: Set<String>, now: Date, calendar: Calendar) -> [ModuleNudge] {
        guard active.contains("shift_swaps") else { return [] }
        return swapNudge(EchStores.swaps.load(defaultValue: []), now: now, calendar: calendar).map { [$0] } ?? []
    }

    /// Une échéance à moins de 3 jours (ou passée) sur un échange que je dois rendre.
    static func swapNudge(_ swaps: [EchSwap], now: Date, calendar: Calendar) -> ModuleNudge? {
        let mine: [EchSwap] = swaps.filter { $0.direction == .gave || $0.status == .toReturn }
        guard let first = EchSwapRules.due(mine, now: now, days: 3, calendar: calendar).first, let due = first.dueDate else { return nil }
        return ModuleNudge(id: "shift_swaps-\(first.id.uuidString)", moduleID: "shift_swaps", priority: 70,
                           symbol: "arrow.left.arrow.right.circle", title: "Échange à rendre",
                           message: "\(first.person) : avant le \(DonneesText.dayTitle(due, calendar: calendar)).")
    }
}
