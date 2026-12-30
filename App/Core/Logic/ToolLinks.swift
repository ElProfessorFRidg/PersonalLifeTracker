import Foundation

/// Où aller après une fonction : celle qui continue vraiment la même idée, une seule. Suivre ces liens ne ramène jamais au départ.
enum ToolLinks {
    /// Vide : l'écran propose déjà la suite, ou il n'y en a pas.
    static func after(_ id: String) -> [String] { return table[ToolMerges.host(of: id)].map { [$0] } ?? [] }

    static let table: [String: String] = [
        // Argent
        "live_earnings": "price_tag", "price_tag": "savings", "savings": "subscriptions", "subscriptions": "until_payday", "debts": "until_payday",
        "tips": "true_hourly_rate", "true_hourly_rate": "travel_cost", "travel_cost": "expenses", "premium_planner": "simulator",
        "tax_threshold": "pay", "extra_time": "payslip_check", "payslip_check": "proof_pack", "share_summary": "proof_pack",
        "glossary": "ask_assistant",
        // Taf
        "proof_pack": "contract_journal", "notice_check": "contract_journal", "weekly_review": "day_replay", "multi_employer": "multi_site",
        "multi_site": "travel_cost", "leaving_job": "job_hunt", "internship_log": "experience_log", "experience_log": "job_hunt",
        "job_hunt": "interview_prep", "interview_prep": "job_duel", "job_duel": "contract_check", "contract_check": "job_perks",
        "replacements": "shift_swaps", "shift_swaps": "team_swaps", "team_swaps": "work_contacts", "work_contacts": "work_messages",
        "work_messages": "travel_departure", "last_minute_offer": "premium_planner", "breaks": "rest_alert", "badge_reminder": "backup_signals",
        // Planning et congés
        "planning_diff": "notice_check", "pattern_detection": "plan_proposals", "load_forecast": "rest_alert",
        "blocked_periods": "availability_planner", "calendar_constraints": "availability_planner", "availability_planner": "meet_up",
        "school_calendar": "leave", "vacation_prep": "vacation_mode", "vacation_mode": "leave",
        // Études
        "class_work_tradeoff": "shift_swaps", "homework": "study_slots", "study_slots": "focus", "flashcards": "exam_mode", "exam_mode": "bac_grade",
        "bac_grade": "grades", "parcoursup": "bac_grade",
        // Trajets et réveil
        "departure_checklist": "travel_departure", "travel_departure": "wake_alarm", "morning_brief": "wake_alarm", "wake_alarm": "short_night",
        "short_night": "rest_alert", "end_of_day_countdown": "going_home",
        // Quotidien
        "day_replay": "recaps", "regularity": "self_compare", "self_compare": "recaps", "trophees": "resolutions", "resolutions": "recaps",
        "rough_day": "notes", "notes": "place_memos", "todos": "appointments", "driving_licence": "appointments", "appointments": "big_day",
        "shopping_list": "wallet_cards", "break_in": "backup_signals"
    ]
}
