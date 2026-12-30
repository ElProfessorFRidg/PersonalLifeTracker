import Foundation

/// Deux fonctions qui ouvrent le même écran, ou dont l'une mène à l'autre : une seule tuile dans Outils.
/// La recherche trouve toujours les deux, et chacune garde son interrupteur.
enum ToolTwins {
    /// La fonction cachée, puis celles qui la remplacent quand l'une est allumée.
    static let table: [String: [String]] = [
        "multi_site": ["multi_employer"],
        "search": ["ask_assistant"],
        "schedule_archive": ["planning_diff"]
    ]

    static func visible(_ ids: Set<String>) -> Set<String> {
        return ids.filter { (id: String) -> Bool in !(table[id] ?? []).contains(where: { ids.contains($0) }) }
    }
}
