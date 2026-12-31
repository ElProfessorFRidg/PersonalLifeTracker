import Foundation

/// Ce que l'app peut écrire à ta place sous un champ : tes réponses d'avant, les plus fréquentes d'abord. Pur.
enum FieldHints {
    static let limit: Int = 6
    /// Une phrase entière ne tient pas dans un bouton.
    static let maxLength: Int = 32

    /// `known` : de la plus récente à la plus ancienne. `common` : réponses courantes, après les tiennes.
    /// Rien de tapé, ou une réponse déjà choisie : toute la liste. Sinon ce qui commence pareil, au début ou à un autre mot.
    static func list(typed: String, known: [String], common: [String] = [], limit: Int = FieldHints.limit) -> [String] {
        let all: [String] = ranked(known: known, common: common)
        let key: String = fold(typed)
        if key.isEmpty || all.contains(where: { fold($0) == key }) { return Array(all.prefix(limit)) }
        let starting: [String] = all.filter { fold($0).hasPrefix(key) }
        let inside: [String] = all.filter { !fold($0).hasPrefix(key) && fold($0).contains(" \(key)") }
        return Array((starting + inside).prefix(limit))
    }

    static func isSame(_ a: String, _ b: String) -> Bool { return fold(a) == fold(b) }

    // MARK: Plusieurs mots séparés par des virgules

    /// Tags proposés pour le mot en cours, sans ceux déjà mis.
    static func tags(typed: String, known: [String]) -> [String] {
        let parts: [String] = typed.components(separatedBy: ",")
        let taken: Set<String> = Set(parts.dropLast().map { fold($0) })
        let last: String = parts.last ?? ""
        return list(typed: last, known: known.filter { !taken.contains(fold($0)) }).filter { !isSame($0, last) }
    }

    /// « fac, bo » et « boulot » donnent « fac, boulot, » : prêt pour le suivant.
    static func adding(_ tag: String, to typed: String) -> String {
        let kept: [String] = typed.components(separatedBy: ",").dropLast().map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return (kept + [tag]).joined(separator: ", ") + ", "
    }

    // MARK: Ordre

    private static func ranked(known: [String], common: [String]) -> [String] {
        var order: [String] = []
        var count: [String: Int] = [:]
        var text: [String: String] = [:]
        for raw in known {
            let clean: String = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let key: String = fold(clean)
            if key.isEmpty || clean.count > maxLength || clean.contains("\n") { continue }
            if count[key] == nil {
                order.append(key)
                text[key] = clean
            }
            count[key, default: 0] += 1
        }
        let mine: [String] = order.enumerated().sorted { (a, b) -> Bool in
            let left: Int = count[a.element] ?? 0
            let right: Int = count[b.element] ?? 0
            return left != right ? left > right : a.offset < b.offset
        }.compactMap { text[$0.element] }
        return mine + common.filter { (c: String) -> Bool in count[fold(c)] == nil }
    }

    private static func fold(_ s: String) -> String {
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
    }
}
