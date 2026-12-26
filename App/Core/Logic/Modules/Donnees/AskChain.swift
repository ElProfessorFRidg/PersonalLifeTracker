import Foundation

/// « Combien je gagne samedi ? » puis « et dimanche ? » : la même question, un autre jour. Pur.
enum AskChain {
    private static let weekday: String = "(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)"
    private static let month: String = "(?:janvier|fevrier|mars|avril|mai|juin|juillet|aout|septembre|octobre|novembre|decembre)"
    private static let monthNames: [String] = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]

    /// Un moment, avec le petit mot qui l'amène. Du plus précis au plus vague.
    private static let moment: String = "\\b(?:"
        + "(?:le )?(?:\(weekday) )?(?:le )?\\d{1,2}(?:er)? \(month)(?: \\d{4})?"
        + "|(?:la |le |l'|l’|les )?(?:semaine|mois|annee|week[- ]?end|an) (?:prochaine?|derniere?|passee?|pro|d'avant|d’avant|d'apres|d’apres|suivante?)"
        + "|cette (?:semaine|annee)|ce (?:mois(?:-ci| ci)?|week[- ]?end|soir|matin)|(?:en |au mois de |au mois d'|pour )?\(month)(?: \\d{4})?"
        + "|en \\d{4}|(?:apres[- ]demain|demain|avant[- ]hier|hier|aujourd'hui|aujourd’hui)(?: (?:soir|matin))?"
        + "|(?:le )?\(weekday)(?: (?:prochain|dernier|soir|matin))?|le \\d{1,2}(?:er)?(?! ?(?:h|€|euro))"
        + ")\\b"
    private static let price: String = "\\d+(?:[ .,]\\d+)* ?(?:€|euros?\\b|balles\\b)"

    /// La question entière. Rend le texte tel quel quand il se suffit, ou quand rien ne le précède.
    static func whole(_ typed: String, after previous: String?) -> String {
        guard let previous = previous else { return typed }
        let text: String = QuickTyping.fixed(typed).trimmingCharacters(in: CharacterSet(charactersIn: " ?!."))
        let flat: String = DonneesText.fold(text)
        guard let lead = flat.range(of: "^(?:et |ou |pareil |et si c'est )+(?:pour |a |alors |du coup )*", options: .regularExpression) else { return typed }
        let rest: String = String(flat[lead.upperBound...])
        // Tes mots à toi, avec leurs accents.
        let own: String = flat.count == text.count ? String(text.suffix(rest.count)) : rest
        // Le reste n'est qu'un moment ou qu'un montant : sinon c'est une vraie question.
        if rest.range(of: "^\(moment)$", options: .regularExpression) != nil {
            let new: String = shifted(rest, from: previous)
            return swap(moment, in: previous, by: new == rest ? own : new)
        }
        if rest.range(of: "^\(price)$", options: .regularExpression) != nil, first(price, in: previous) != nil { return swap(price, in: previous, by: own) }
        // « Et en net ? », « et par an ? » : même chose, compté autrement.
        for side in ["en (?:net|brut)", "par (?:an|mois|semaine|jour|heure)"] where rest.range(of: "^\(side)$", options: .regularExpression) != nil {
            guard DonneesText.hasStem(DonneesText.words(previous), ["gagn", "paye", "touch", "salaire", "paie", "boss", "heure"]) else { return typed }
            // « Par an » remplace le moment : « ce mois-ci par an » ne veut rien dire.
            if side.hasPrefix("par"), first(side, in: previous) == nil, first(moment, in: previous) != nil { return swap(moment, in: previous, by: own) }
            return swap(side, in: previous, by: own)
        }
        return typed
    }

    private static func first(_ pattern: String, in text: String) -> Range<String.Index>? {
        return DonneesText.fold(text).range(of: pattern, options: .regularExpression)
    }

    private static func swap(_ pattern: String, in previous: String, by new: String) -> String {
        let flat: String = DonneesText.fold(previous)
        guard let old = first(pattern, in: previous) else {
            return previous.trimmingCharacters(in: CharacterSet(charactersIn: " ?!.")) + " \(new) ?"
        }
        // Les accents partis, chaque lettre garde sa place : on coupe dans le texte d'origine.
        guard flat.count == previous.count else { return flat.replacingCharacters(in: old, with: new) }
        let start: Int = flat.distance(from: flat.startIndex, to: old.lowerBound)
        let end: Int = flat.distance(from: flat.startIndex, to: old.upperBound)
        return String(previous.prefix(start)) + new + String(previous.dropFirst(end))
    }

    /// La suite probable, à toucher : le lendemain, la semaine d'à côté, le mois d'avant.
    static func next(_ question: String) -> String? {
        // « Grève demain » n'appelle pas « et après-demain ? » : seulement les heures, l'argent et le planning.
        guard DonneesText.hasStem(DonneesText.words(question), ["gagn", "boss", "heure", "taf", "travail", "libre", "quoi", "finis", "commence", "cours", "paye"]), let found = first(moment, in: question) else { return nil }
        let said: String = String(DonneesText.fold(question)[found])
        let words: [String] = said.split(separator: " ").map { String($0) }
        if said.contains("semaine") { return said.contains("proch") || said.hasSuffix("pro") ? "Et cette semaine ?" : (said.hasPrefix("cette") ? "Et la semaine prochaine ?" : nil) }
        if said.hasPrefix("ce mois") { return "Et le mois dernier ?" }
        if said == "aujourd'hui" || said == "ce soir" { return "Et demain ?" }
        if said == "demain" { return "Et après-demain ?" }
        if let index = monthNames.firstIndex(where: { words.contains(DonneesText.fold($0)) }), !words.contains(where: { Int($0) != nil }) { return "Et en \(monthNames[(index + 11) % 12]) ?" }
        if let index = DonneesText.weekdays.firstIndex(where: { said == $0 }) { return "Et \(DonneesText.weekdays[(index + 1) % 7]) ?" }
        return nil
    }

    /// « Le mois d'avant » après « octobre » : septembre. « Novembre » tout seul : « en novembre ».
    private static func shifted(_ said: String, from previous: String) -> String {
        let isBefore: Bool = said.hasSuffix("avant")
        let isAfter: Bool = said.hasSuffix("apres") || said.hasSuffix("suivant") || said.hasSuffix("suivante")
        if isBefore || isAfter {
            if said.contains("mois"), let old = DonneesText.words(previous).compactMap({ (word: String) -> Int? in monthNames.firstIndex { DonneesText.fold($0) == word } }).first {
                return "en \(monthNames[(old + (isBefore ? 11 : 1)) % 12])"
            }
            if said.contains("semaine") { return isBefore ? "la semaine dernière" : "la semaine prochaine" }
            if said.contains("mois") { return isBefore ? "le mois dernier" : "le mois prochain" }
            if said.contains("week") { return isBefore ? "le week-end dernier" : "le week-end prochain" }
        }
        if let index = monthNames.firstIndex(where: { DonneesText.fold($0) == said }) { return "en \(monthNames[index])" }
        return said
    }
}
