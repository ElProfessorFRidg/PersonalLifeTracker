import Foundation

/// Une fonction ouvrable sans passer par l'app : appui long sur l'icône, recherche de l'iPhone.
struct ToolDoor: Equatable {
    let moduleID: String
    let title: String
}

/// Quelles fonctions se mettent à portée de l'écran d'accueil du téléphone. Pur.
enum ToolDoors {
    /// iOS montre quatre raccourcis : deux sont pris par « Démarrer » et « Importer ».
    static let shortcuts: Int = 2
    static let prefix: String = "plt.quick.tool."

    /// Ce qui sert maintenant d'abord, puis les dernières ouvertes. Une fonction n'apparaît qu'une fois, coupée elle n'apparaît pas.
    static func choose(picks: [ToolDoor], recents: [ToolDoor], active: Set<String>) -> [ToolDoor] {
        var seen: Set<String> = []
        let all: [ToolDoor] = (picks + recents).filter { active.contains($0.moduleID) && seen.insert($0.moduleID).inserted }
        return Array(all.prefix(shortcuts))
    }

    static func type(for id: String) -> String { return prefix + id }

    /// L'identifiant de la fonction dans le type d'un raccourci. Nil : ce n'en est pas un.
    static func moduleID(type: String) -> String? {
        guard type.hasPrefix(prefix) else { return nil }
        let id: String = String(type.dropFirst(prefix.count))
        return ModuleRegistry.definition(for: id) == nil ? nil : id
    }

    /// Les mots qui trouvent une fonction dans la recherche de l'iPhone.
    static func words(for module: ModuleDefinition) -> [String] {
        let inside = ToolMerges.words(of: module.id)
        let own: [String] = SearchWords.split(([module.title] + inside.titles).joined(separator: " ")).filter { $0.count > 2 }
        let more: [String] = ([ModuleKeywords.words(for: module.id)] + inside.keywords).joined(separator: " ").split(separator: " ").map { String($0) }
        var seen: Set<String> = []
        return (own + more).filter { seen.insert($0).inserted }
    }

    /// Change quand il faut refaire l'index : une fonction allumée ou coupée, une nouvelle version.
    static func signature(ids: [String], version: String) -> String {
        return version + "|" + ids.sorted().joined(separator: ",")
    }
}
