import Foundation

/// Endroits de l'app où une fonction d'Outils sert vraiment.
enum ToolSpot: CaseIterable {
    /// Menu d'une semaine du Planning.
    case week
    case comingDay
    case pastDay
    case workPlace
    case classPlace
    case pay
    case weekStats
    case monthStats
    case runningWork
    case endedWork
    case contract
    case timetable

    /// Faux quand l'écran montre un jour, un lieu ou une semaine choisis : une valeur d'aujourd'hui y tromperait.
    var isAboutNow: Bool {
        switch self {
        case .pay, .contract, .timetable, .runningWork: return true
        case .week, .comingDay, .pastDay, .workPlace, .classPlace, .weekStats, .monthStats, .endedWork: return false
        }
    }

    /// Fonctions proposées ici, la plus utile d'abord. Le reste vit dans Outils.
    var toolIDs: [String] {
        switch self {
        case .week: return ["schedule_rotation", "plan_proposals", "availability_planner", "meet_up"]
        case .comingDay: return ["work_messages", "blocked_periods", "study_slots"]
        case .pastDay: return ["day_replay"]
        case .workPlace: return ["place_memos", "work_contacts", "badge_reminder", "departure_checklist"]
        case .classPlace: return ["place_memos", "departure_checklist"]
        case .pay: return ["payslip_check", "pay_date", "month_forecast", "price_tag"]
        case .weekStats: return ["self_compare", "regularity"]
        case .monthStats: return ["trophees", "heatmap", "self_compare", "regularity"]
        case .runningWork: return ["end_of_day_countdown", "going_home"]
        case .endedWork: return ["day_replay", "tips", "extra_time"]
        case .contract: return ["job_perks", "contract_journal", "work_messages", "work_contacts"]
        case .timetable: return ["homework", "grades", "flashcards", "exam_mode"]
        }
    }
}

enum ToolSpots {
    /// Fonctions qui sonnent, coupent le suivi ou changent un calcul : un interrupteur, jamais d'activation parce qu'on a ouvert l'écran.
    static let switched: Set<String> = [
        "morning_brief", "end_of_day_countdown", "departure_checklist", "badge_reminder", "vacation_prep", "travel_departure", "short_night",
        "weekend_preview", "holiday_outlook", "wake_alarm", "send_hours_reminder", "rest_alert", "exam_mode", "vacation_mode", "breaks",
        "pay_period", "multi_employer", "biometric_lock", "nfc", "backup_signals", "tamper_log", "parcoursup", "job_hunt", "big_day", "homework", "driving_licence", "appointments", "todos", "subscriptions"
    ]
}
