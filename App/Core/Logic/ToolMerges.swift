import Foundation

/// Des fonctions devenues une partie d'une autre : un seul écran, un seul interrupteur. Leur nom marche toujours dans la recherche,
/// Demande-moi, les notifications et Siri ; il ouvre l'écran qui les contient, au bon endroit.
enum ToolMerges {
    /// La partie, puis la fonction qui la contient.
    static let hosts: [String: String] = [
        "icloud": "folder_backup",
        "undo_safety": "folder_backup",
        "nfc": "backup_signals",
        "exam_budget": "exam_mode",
        "pay_reconciliation": "payslip_check",
        "send_hours_reminder": "share_summary",
        "tamper_log": "proof_pack",
        "return_recap": "vacation_mode",
        "vacation_prep": "vacation_mode",
        "travel_calibration": "travel_departure",
        "end_prediction": "end_of_day_countdown",
        "low_period_alert": "load_forecast",
        "missing_hours": "weekly_review",
        "now_card": "weekly_review",
        "month_forecast": "pay",
        "pay_period": "pay",
        "pay_date": "until_payday",
        "biometric_lock": "privacy_shield",
        "delay_log": "work_messages",
        "planning_text": "planning_ocr",
        "share_import": "planning_ocr",
        "data_trust": "reliability_center",
        "detection_help": "reliability_center",
        "clock_check": "reliability_center",
        "battery_recovery": "reliability_center",
        "place_discovery": "reliability_center",
        "place_calibration": "reliability_center",
        "heatmap": "recaps",
        "constraint_counters": "recaps",
        "weekly_balance": "recaps",
        "schedule_archive": "recaps",
        "age_rules": "rest_alert",
        "holiday_outlook": "school_calendar",
        "schedule_rotation": "pattern_detection",
        "weekend_preview": "smart_notifications",
        "day_assistant": "weekly_review",
        "search": "ask_assistant",
        "voice_corrections": "ask_assistant",
        "morning_brief": "smart_notifications",
        "self_compare": "regularity",
        "calendar_constraints": "blocked_periods"
    ]

    /// Les noms d'avant, toujours compris par la recherche.
    static let formerNames: [String: [String]] = [
        "weekly_review": ["Revue de la semaine"],
        "shift_swaps": ["Échanges de créneaux"],
        "last_minute_offer": ["Créneau de dernière minute"],
        "employment": ["Employeurs et contrats"],
        "leave": ["Congés payés"],
        "rest_alert": ["Alerte de repos"],
        "pattern_detection": ["Habitudes de planning"],
        "school_calendar": ["Vacances scolaires"],
        "payslip_check": ["Vérifier ma fiche de paie"],
        "savings": ["Objectifs d'épargne"],
        "notes": ["Notes de journée"],
        "recaps": ["Bilans et récaps"],
        "wake_alarm": ["Réveil automatique"],
        "live_activity_widgets": ["Widgets et écran verrouillé"]
    ]

    /// Elles agissent toutes seules (une copie par jour, un rappel par mois, une question) : elles gardent leur choix, posé dans l'écran qui les contient.
    static let options: Set<String> = ["undo_safety", "send_hours_reminder", "tamper_log", "missing_hours", "now_card", "place_discovery", "place_calibration",
                                       "holiday_outlook", "weekend_preview", "day_assistant", "morning_brief", "calendar_constraints"]

    /// Toujours là, sans interrupteur dans Fonctions : les réglages, où leur propre choix suffit, et la barre d'Outils, qui cherche et répond.
    static let settings: Set<String> = ["smart_notifications", "privacy_shield", "live_activity_widgets", "folder_backup", "reliability_center", "ask_assistant"]

    /// Ce qui revient allumé après avoir été coupé, sans remettre un vieux réglage oublié.
    static let revivable: [String] = settings.sorted() + ["biometric_lock", "pay_date", "pay_period"]

    /// Ce que la fusion a déjà traité une fois.
    static let settledIDs: [String] = Array(Set(hosts.keys).union(settings)).sorted()

    static func isPart(_ id: String) -> Bool { return hosts[id] != nil }

    /// La fonction à montrer pour cet identifiant : elle-même, ou celle qui la contient.
    static func host(of id: String) -> String { return hosts[id] ?? id }

    /// Ce que touche l'interrupteur : une option garde le sien, une autre partie suit sa fonction.
    static func switched(_ id: String) -> String { return options.contains(id) ? id : host(of: id) }

    static func parts(of host: String) -> [String] { return hosts.filter { $0.value == host }.map { $0.key }.sorted() }

    /// Les mêmes fonctions, sans leurs parties ni doublon, dans l'ordre.
    static func hosts(of ids: [String]) -> [String] {
        var seen: Set<String> = []
        return ids.map { host(of: $0) }.filter { seen.insert($0).inserted }
    }

    /// Une partie est allumée quand sa fonction l'est, et que ce dont elle a besoin aussi.
    static func settled(_ ids: Set<String>) -> Set<String> {
        let ids: Set<String> = ids.union(settings)
        var result: Set<String> = ids
        for (part, host) in hosts where !options.contains(part) {
            let needs: [String] = ModuleRegistry.definition(for: part)?.requires ?? []
            if ids.contains(host) && needs.allSatisfy({ ids.contains($0) }) { result.insert(part) } else { result.remove(part) }
        }
        return result
    }

    /// Au moment de la fusion : une partie dont tu te servais allume la fonction qui la contient, une seule fois.
    /// Sauf si les deux sont allumées d'origine : la fonction coupée, c'est toi qui l'as voulu.
    static func carried(_ ids: Set<String>, done: Set<String>) -> (ids: Set<String>, turnedOn: Set<String>) {
        var result: Set<String> = ids
        for part in hosts.keys.sorted() where ids.contains(part) && !done.contains(part) {
            guard let host = hosts[part], !result.contains(host), let module = ModuleRegistry.definition(for: host),
                  !module.defaultOn || ModuleRegistry.definition(for: part)?.defaultOn == false else { continue }
            result = ModuleRules.enabling(host, in: result)
        }
        return (ids: result, turnedOn: Set(hosts.values).intersection(result.subtracting(ids)))
    }

    /// Les mots des parties trouvent la fonction qui les contient.
    static func words(of host: String) -> (titles: [String], summaries: [String], keywords: [String]) {
        let modules: [ModuleDefinition] = parts(of: host).compactMap { ModuleRegistry.definition(for: $0) }
        return (titles: modules.map { $0.title } + (formerNames[host] ?? []), summaries: modules.map { $0.summary }, keywords: modules.map { ModuleKeywords.words(for: $0.id) })
    }
}

/// Ici et pas dans ModuleRegistry.swift : la cible des tests d'écran compile ce fichier seul.
extension ModuleRegistry {
    /// Modules cochés par défaut (noyau compris).
    static var defaultEnabledIDs: Set<String> {
        var ids: Set<String> = []
        for m in all where m.defaultOn || m.isMandatory { ids.insert(m.id) }
        return ToolMerges.settled(ids)
    }
}
