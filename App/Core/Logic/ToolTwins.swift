import Foundation

/// Deux fonctions qui ouvrent le même écran, ou dont l'une mène à l'autre : une seule tuile dans Outils.
/// La recherche trouve toujours les deux, et chacune garde son interrupteur.
enum ToolTwins {
    /// La fonction cachée, puis celles qui la remplacent quand l'une est allumée.
    static let table: [String: [String]] = [
        "missing_hours": ["weekly_review"],
        "planning_text": ["planning_ocr"],
        "battery_recovery": ["reliability_center", "clock_check"],
        "clock_check": ["reliability_center"],
        "data_trust": ["reliability_center"],
        "share_import": ["planning_ocr"],
        "delay_log": ["work_messages"],
        "pay_date": ["until_payday"],
        "multi_site": ["multi_employer"],
        "biometric_lock": ["privacy_shield"],
        "now_card": ["day_assistant"],
        "search": ["ask_assistant"],
        "schedule_archive": ["planning_diff"]
    ]

    static func visible(_ ids: Set<String>) -> Set<String> {
        return ids.filter { (id: String) -> Bool in !(table[id] ?? []).contains(where: { ids.contains($0) }) }
    }
}
