import Foundation

/// Comparaison d'un mot tapé avec les mots connus : début de mot, pluriel, verbe, une faute de frappe. Pur.
enum SearchWords {
    static func split(_ text: String) -> [String] {
        return ModuleCatalog.normalize(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { String($0) }
    }

    /// `typo` : seulement quand rien n'a été trouvé sans, sinon « manger » ramène « manager ».
    static func finds(_ word: String, in known: [String], typo: Bool = false) -> Bool {
        return finds(parts: split(word), in: known, typo: typo)
    }

    /// Le même, avec le mot tapé déjà découpé.
    static func finds(parts: [String], in known: [String], typo: Bool = false) -> Bool {
        if parts.isEmpty { return false }
        return parts.allSatisfy { (p: String) -> Bool in known.contains { isSame(p, $0, typo: typo) } }
    }

    private static func isSame(_ typed: String, _ word: String, typo: Bool) -> Bool {
        if word.hasPrefix(typed) { return true }
        // « réveiller » trouve « réveil », « impôts » trouve « impôt ».
        if word.count >= 4 && typed.hasPrefix(word) && typed.count - word.count <= 3 { return true }
        // Deux mots collés : « justificatif » dans « autojustificatif », jamais « clé » dans « article ».
        if typed.count >= 6 && word.contains(typed) { return true }
        return typo && typed.count >= 5 && word.first == typed.first && BilansSearch.isNear(typed, word)
    }
}
