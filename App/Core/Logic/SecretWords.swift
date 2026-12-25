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
        (["merci", "merci beaucoup"], Reply(text: "Avec plaisir.", symbol: "heart.fill")),
        (["salut", "bonjour", "coucou", "hello", "yo"], Reply(text: "Salut ! Tu cherches quoi ?", symbol: "hand.wave.fill")),
        (["je t'aime", "je taime"], Reply(text: "Moi aussi. Bon, on compte ces heures ?", symbol: "heart.fill")),
        (["42"], Reply(text: "C'est la réponse. Il manque la question.", symbol: "sparkles")),
        (["cafe", "un cafe"], Reply(text: "Bonne idée. Je garde l'heure.", symbol: "cup.and.saucer.fill")),
        (["la flemme", "flemme"], Reply(text: "Ça arrive. Moi je compte, toi tu souffles.", symbol: "moon.zzz.fill")),
        (["pluie", "neige", "bocal", "confettis", "surprise"], Reply(text: "Regarde en l'air.", symbol: "cloud.rain.fill", isRain: true))
    ]

    /// Le mot entier, jamais un bout : « cafétéria » cherche ton lieu.
    static func reply(to query: String) -> Reply? {
        let clean: String = ModuleCatalog.normalize(query).replacingOccurrences(of: "\u{2019}", with: "'")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "!?.")))
        return replies.first(where: { $0.words.contains(clean) })?.reply
    }
}
