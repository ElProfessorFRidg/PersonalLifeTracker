import SwiftUI

/// Argent : point d'entrée unique des modules de ce groupe.
enum PaieModules: ModuleGroup {
    static let ids: [String] = [
        "simulator",
        "month_forecast",
        "premium_planner",
        "live_earnings",
        "true_hourly_rate",
        "pay_date",
        "savings",
        "pay_period",
        "payslip_check",
        "pay_reconciliation",
        "expenses",
        "travel_cost",
        "tax_threshold"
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
