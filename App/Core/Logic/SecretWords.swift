import Foundation

/// Quelques mots tapés dans la recherche ont une réponse à eux. Pur.
enum SecretWords {
    struct Reply: Equatable {
        let text: String
        let symbol: String
        /// Tes heures tombent en pluie.
        var isRain: Bool = false
    }

    private static let replies: [(words: [String], reply: Reply)] = [
        (["merci", "merci beaucoup", "mrc", "mrci", "thx"], Reply(text: "Avec plaisir.", symbol: "heart.fill")),
        (["salut", "bonjour", "coucou", "hello", "yo", "slt", "cc", "wsh", "wesh", "bjr", "bonsoir", "hey"], Reply(text: "Salut ! Tu cherches quoi ?", symbol: "hand.wave.fill")),
        (["ca va", "ca va toi", "tu vas bien", "comment ca va", "bien ou quoi"], Reply(text: "Tranquille. Et toi, ta journée ?", symbol: "hand.wave.fill")),
        (["t'es nul", "tu es nul", "t'es nulle", "tu sers a rien", "nul"], Reply(text: "Aïe. Dis-moi ça autrement, je réessaie.", symbol: "arrow.counterclockwise")),
        (["je t'aime", "je taime"], Reply(text: "Moi aussi. Bon, on compte ces heures ?", symbol: "heart.fill")),
        (["mdr", "ptdr", "lol", "haha"], Reply(text: "Content que ça te fasse rire. On bosse quand ?", symbol: "face.smiling")),
        (["42"], Reply(text: "C'est la réponse. Il manque la question.", symbol: "sparkles")),
        (["cafe", "un cafe"], Reply(text: "Bonne idée. Je garde l'heure.", symbol: "cup.and.saucer.fill")),
        (["la flemme", "flemme"], Reply(text: "Ça arrive. Moi je compte, toi tu souffles.", symbol: "moon.zzz.fill")),
        (["pluie", "neige", "bocal", "confettis", "surprise"], Reply(text: "Regarde en l'air.", symbol: "cloud.rain.fill", isRain: true))
    ]

    /// Le mot entier, jamais un bout : « cafétéria » cherche ton lieu.
    static func reply(to query: String) -> Reply? {
        let clean: String = ModuleCatalog.normalize(query).replacingOccurrences(of: "\u{2019}", with: " ").replacingOccurrences(of: "'", with: " ")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "!?.")))
        func find(_ said: String) -> Reply? { return replies.first(where: { $0.words.contains { $0.replacingOccurrences(of: "'", with: " ") == said } })?.reply }
        if let found = find(clean) { return found }
        // « Salut, ça va ? » : la réponse à la question, pas au bonjour.
        let parts: [String] = clean.components(separatedBy: CharacterSet(charactersIn: " ,")).filter { !$0.isEmpty }
        guard parts.count > 1, find(parts[0]) == find("salut") else { return nil }
        return find(parts.dropFirst().joined(separator: " "))
    }
}
