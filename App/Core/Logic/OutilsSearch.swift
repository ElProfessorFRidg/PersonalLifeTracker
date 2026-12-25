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

/// Dernières fonctions ouvertes, la plus récente d'abord, gardées sur le téléphone.
enum RecentTools {
    static let key: String = "plt.tools.recent"
    static let limit: Int = 8

    static func decode(_ raw: String) -> [String] {
        return raw.split(separator: ",").map { String($0) }
    }

    /// `id` passe en tête, sans doublon. Pur.
    static func added(_ id: String, to raw: String) -> String {
        let ids: [String] = [id] + decode(raw).filter { $0 != id }
        return ids.prefix(limit).joined(separator: ",")
    }

    static func record(_ id: String, defaults: UserDefaults = UserDefaults.standard) {
        defaults.set(added(id, to: defaults.string(forKey: key) ?? ""), forKey: key)
        ToolHabits.record(id, defaults: defaults)
    }
}
