import Foundation

/// Le prénom du bonjour : celui que tu donnes, sinon ce que ton nom sur le planning laisse deviner. Pur.
enum FirstName {
    static let key: String = "plt.profile.firstName"
    static let planningKey: String = "plt.planning.profileNames"
    /// « Pas maintenant » : l'Accueil ne redemande plus, le champ reste dans Réglages.
    static let askedKey: String = "plt.profile.firstNameAsked"
    static let maxLength: Int = 24

    struct Guess: Equatable {
        let name: String
        /// Vrai quand le nom de famille est écrit en majuscules à côté : « DUPONT Léa ». Sinon ça peut être un nom de famille.
        let isSure: Bool
    }

    /// Espaces en trop retirés, première lettre en majuscule, longueur bornée.
    static func cleaned(_ text: String) -> String {
        let words: [String] = text.components(separatedBy: CharacterSet.whitespacesAndNewlines).filter { !$0.isEmpty }
        let joined: String = String(words.joined(separator: " ").prefix(maxLength)).trimmingCharacters(in: .whitespaces)
        return joined.prefix(1).uppercased() + joined.dropFirst()
    }

    /// Celui qui s'affiche après « Bonjour ». Un simple indice ne suffit pas : « Bonjour Dupont » tomberait mal.
    static func shown(typed: String, planning: String) -> String? {
        let own: String = cleaned(typed)
        if !own.isEmpty { return own }
        guard let found = guess(planning: planning), found.isSure else { return nil }
        return found.name
    }

    /// « Prénom, nom, initiales » tels qu'écrits sur le planning. Nil quand il n'y a que des initiales.
    static func guess(planning: String) -> Guess? {
        let names: [[String]] = planning.components(separatedBy: CharacterSet(charactersIn: ",;\n"))
            .map { (name: String) -> [String] in
                return name.components(separatedBy: CharacterSet.whitespacesAndNewlines).filter { isWord($0) }
            }
            .filter { !$0.isEmpty }
        for words in names where words.contains(where: { isUpper($0) }) {
            if let first = words.first(where: { !isUpper($0) }) { return Guess(name: cleaned(first), isSure: true) }
        }
        guard let word = names.first?.first else { return nil }
        return Guess(name: cleaned(isUpper(word) ? word.lowercased().capitalized : word), isSure: false)
    }

    /// « Je m'appelle Sam », « moi c'est Léa » : un seul prénom, et rien derrière.
    static func said(_ text: String) -> String? {
        let clean: String = text.replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: " .!"))
        let name: String = "(\\p{L}{2,}(?:[- ]\\p{Lu}\\p{L}+)?)"
        for pattern in ["^(?i:je m'?\\s?appell?e|mon pr[ée]nom,? (?:c'est|est)) \(name)$", "^(?i:moi,? c'est|appelle[- ]moi) (?=\\p{Lu})\(name)$"] {
            guard let regex = try? NSRegularExpression(pattern: pattern), let match = regex.firstMatch(in: clean, range: NSRange(clean.startIndex..., in: clean)),
                  let range = Range(match.range(at: 1), in: clean) else { continue }
            let found: String = cleaned(String(clean[range]))
            let plain: String = DonneesText.fold(found)
            if DonneesText.weekdays.contains(plain) || plain.hasPrefix("pas ") || ["pas", "comment", "demain", "quand", "bon", "plus"].contains(plain) { return nil }
            return found
        }
        return nil
    }

    private static func isUpper(_ word: String) -> Bool {
        return word == word.uppercased()
    }

    /// Des lettres seulement, et pas des initiales (« L. », « LM », « LMD »).
    private static func isWord(_ word: String) -> Bool {
        let isText: Bool = word.allSatisfy { (c: Character) -> Bool in c.isLetter || c == "-" || c == "'" || c == "’" }
        return isText && word.count >= 2 && !(isUpper(word) && word.count <= 3)
    }
}
