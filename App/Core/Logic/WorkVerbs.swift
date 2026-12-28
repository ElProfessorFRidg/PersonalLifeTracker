import Foundation

/// « J'ai livré de 19h à 22h30 », « je garde Léo mercredi 14h 18h » : du taf, dit avec le verbe du métier. Pur.
enum WorkVerbs {
    private static let past: Set<String> = ["livre", "garde", "surveille", "encadre", "anime", "vendange", "tenu"]
    private static let present: Set<String> = ["livre", "garde", "surveille", "encadre", "anime", "vendange", "tiens"]
    /// Ce qui se garde ou se tient sans être un taf.
    private static let things: [String] = ["voiture", "place", "cle", "sac", "code", "telephone", "ticket", "facture", "espoir", "argent", "promesse", "parole", "rythme", "coup"]
    private static let anchors: Set<String> = ["de", "ce", "cet", "cette", "hier", "avant", "aujourd'hui", "demain", "chez"]

    /// La même phrase avec « bossé » ou « bosse ». Il faut deux heures écrites : sans elles, rien ne change.
    static func plain(_ text: String) -> String {
        if text.contains("?") || DonneesText.matches("\\b\\d{1,2} ?(?:h|:)|\\b(?:midi|minuit)\\b", in: text.lowercased()).count != 2 { return text }
        let typed: [String] = text.split(separator: " ").map { String($0) }
        let words: [String] = typed.map { DonneesText.fold($0).replacingOccurrences(of: "\u{2019}", with: "'") }
        guard words.count > 2, words.count < 16, !words.contains(where: { (word: String) -> Bool in things.contains { word.hasPrefix($0) } }) else { return text }
        let verb: Int
        let start: String
        if words[0] == "j'ai", past.contains(words[1]) { verb = 1; start = "j'ai bossé" }
        else if words[0] == "je", present.contains(words[1]) { verb = 1; start = "je bosse" }
        else { return text }
        guard let anchor = words.indices.first(where: { $0 > verb && isAnchor(words, $0) }) else { return text }
        return ([start] + typed[anchor...]).joined(separator: " ")
    }

    private static func isAnchor(_ words: [String], _ index: Int) -> Bool {
        let word: String = words[index]
        if word == "le" { return index + 1 < words.count && isDay(words[index + 1]) }
        return anchors.contains(word) || isDay(word)
    }

    private static func isDay(_ word: String) -> Bool { return DonneesText.weekdays.contains(word) || (word.first?.isNumber ?? false) }
}
