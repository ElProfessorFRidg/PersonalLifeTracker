import Foundation

/// Choisir ses favoris carte par carte : une douzaine de fonctions à la fois, les plus parlantes d'abord. Pur.
enum ToolSorting {
    static let seenKey: String = "plt.tools.sorted"
    static let round: Int = 10

    static let everyday: [String] = [
        "month_forecast", "true_hourly_rate", "weekly_balance", "savings", "premium_planner", "price_tag", "leave", "pay_date", "payslip_check",
        "holiday_outlook", "leaving_job", "tips", "until_payday", "subscriptions", "debts", "expenses", "going_home", "regularity", "heatmap", "load_forecast", "trophees", "resolutions", "meet_up", "shopping_list", "wallet_cards", "driving_licence", "appointments", "todos", "shift_swaps", "last_minute_offer", "work_messages",
        "day_replay", "travel_cost", "self_compare", "work_contacts", "till_codes", "experience_log", "contract_check", "job_perks", "job_duel", "simulator", "glossary"
    ]
    static let school: [String] = ["flashcards", "study_slots", "grades", "bac_grade", "exam_budget", "class_work_tradeoff", "school_calendar"]

    /// Les prochaines cartes. Celles qui sonnent ont leur interrupteur ailleurs, celles déjà vues ne reviennent pas.
    static func next(pinned: [String], seen: Set<String>, recent: [String], active: Set<String>, isStudent: Bool) -> [String] {
        var done: Set<String> = seen.union(pinned)
        let known: Set<String> = Set(everyday + school)
        let order: [String] = recent.filter { known.contains($0) } + (isStudent ? school + everyday : everyday)
        let list: [String] = order.filter { (id: String) -> Bool in
            if !active.contains(id) && ToolSpots.switched.contains(id) { return false }
            return done.insert(id).inserted
        }
        return Array(list.prefix(round))
    }
}
