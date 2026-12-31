import Foundation

/// Recherche de l'onglet Outils avec les mots de tous les jours : "combien je gagne" cherche "gagne".
enum OutilsSearch {
    static let emptyWords: Set<String> = [
        "a", "au", "aux", "ce", "combien", "comment", "d", "dans", "de", "des", "du", "en", "est", "et", "j", "je", "l", "la", "le", "les",
        "m", "ma", "me", "mes", "mon", "ou", "pour", "quand", "que", "quel", "quelle", "sur", "t", "ta", "te", "tes", "ton", "un", "une", "voir"
    ]

    /// La recherche sans les petits mots. Si elle n'en contient que des petits, elle reste telle quelle.
    static func essential(_ query: String) -> String {
        let words: [String] = query.split(whereSeparator: { $0 == " " || $0 == "'" || $0 == "\u{2019}" || $0 == "\n" }).map { String($0) }
        let kept: [String] = words.filter { !emptyWords.contains($0.lowercased()) }
        return kept.isEmpty ? query : kept.joined(separator: " ")
    }
}

/// Favoris de l'onglet Outils, gardés sur le téléphone.
enum PinnedTools {
    static let key: String = "plt.tools.pinned"
    /// Favoris de départ, tant que l'utilisateur n'a rien changé.
    static let defaultRaw: String = "pay,contract_hours,school_timetable,availability_planner"

    static func decode(_ raw: String) -> [String] {
        return ToolMerges.hosts(of: raw.split(separator: ",").map { String($0) })
    }

    /// Ajoute en fin de liste ou retire. Pur.
    static func toggled(_ id: String, in raw: String) -> String {
        var ids: [String] = decode(raw)
        if let index = ids.firstIndex(of: id) {
            ids.remove(at: index)
        } else {
            ids.append(id)
        }
        return ids.joined(separator: ",")
    }
}

/// Dernières fonctions ouvertes, la plus récente d'abord, gardées sur le téléphone.
enum RecentTools {
    static let key: String = "plt.tools.recent"
    static let limit: Int = 8

    static func decode(_ raw: String) -> [String] {
        return ToolMerges.hosts(of: raw.split(separator: ",").map { String($0) })
    }

    /// `id` passe en tête, sans doublon. Pur.
    static func added(_ id: String, to raw: String) -> String {
        let ids: [String] = ToolMerges.hosts(of: [id] + decode(raw))
        return ids.prefix(limit).joined(separator: ",")
    }

    static func record(_ id: String, defaults: UserDefaults = UserDefaults.standard) {
        defaults.set(added(id, to: defaults.string(forKey: key) ?? ""), forKey: key)
        ToolHabits.record(id, defaults: defaults)
    }
}
