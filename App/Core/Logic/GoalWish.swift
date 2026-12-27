import Foundation

/// « Objectif 500 € pour le permis », « je veux économiser 1000 € d'ici juin ». Pur.
struct GoalWish: Equatable {
    var name: String
    var cents: Int
    /// « D'ici juin » : le premier du mois.
    var by: Date?

    static let plainName: String = "Mon objectif"

    var goal: ArgentGoal { return ArgentGoal(name: name, targetCents: cents, targetDate: by) }

    /// De quoi arriver à temps. Un mois entamé compte. Nil sans date.
    static func perMonth(_ cents: Int, by: Date?, now: Date, calendar: Calendar) -> Int? {
        guard let by = by, let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: by).day, days > 0 else { return nil }
        let months: Int = max(1, Int((Double(days) / 30.44).rounded()))
        return (cents + months * 100 - 1) / (months * 100) * 100
    }

    static func read(_ query: String, now: Date, calendar: Calendar) -> GoalWish? {
        let text: String = query.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "[\u{00A0}\u{202F}]", with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " .!"))
        let plain: String = DonneesText.fold(text)
        let words: Set<String> = Set(DonneesText.words(text))
        if text.contains("?") || text.count > 90 || !words.isDisjoint(with: ["combien", "comment", "quand", "deja", "mis", "mets", "impot", "impots"]) { return nil }
        let isGoal: Bool = plain.range(of: "^(?:mon |nouvel |j'ai (?:un |comme )?)?objectif\\b", options: .regularExpression) != nil
        let isWanted: Bool = plain.range(of: "^(?:je (?:veux|voudrais|dois|vais)|j'aimerais|il faut que je|faut que je|j'essaie d'|j'essaie de)", options: .regularExpression) != nil
            && plain.range(of: "\\b(?:econom|epargn|mettre? (?:\\d+ ?(?:€|euros?|balles)? )?de cote)", options: .regularExpression) != nil
        let isSaving: Bool = plain.hasPrefix("j'economise") || plain.hasPrefix("economiser ") || plain.hasPrefix("epargner ")
        guard isGoal || isWanted || isSaving else { return nil }
        // « 50 € par mois » est un rythme, pas un but.
        if plain.range(of: "\\b(?:par|chaque|tous les|toutes les) (?:mois|semaine|jour|an)", options: .regularExpression) != nil { return nil }
        var rest: String = " " + text + " "
        let dated: (date: Date, said: String)? = deadline(plain, now: now, calendar: calendar)
        if plain.range(of: "\\b(?:d'ici|avant)\\b", options: .regularExpression) != nil && dated == nil { return nil }
        if let said = dated?.said { rest = without(said, in: rest) }
        let price: String = "(?<![\\p{L}\\d.,])(\\d{1,3}(?: \\d{3})+|\\d{1,6}(?:[.,]\\d{1,2})?) ?(€|euros?|balles|e\\b|k€|k\\b)?(?!\\d| ?(?:h\\b|heures?|min|km|%|sur \\d|jours?))"
        guard let regex = try? NSRegularExpression(pattern: price, options: .caseInsensitive) else { return nil }
        let found: [NSTextCheckingResult] = regex.matches(in: rest, range: NSRange(rest.startIndex..., in: rest))
        guard found.count == 1, let one = found.first, let whole = Range(one.range, in: rest), let number = Range(one.range(at: 1), in: rest),
              var cents = ArgentParse.cents(rest[number].replacingOccurrences(of: " ", with: "")), cents > 0 else { return nil }
        let unit: String = Range(one.range(at: 2), in: rest).map { rest[$0].lowercased() } ?? ""
        // « Objectif 25 » peut parler d'heures ou de notes.
        if unit.isEmpty && isGoal && cents < 10_000 { return nil }
        if unit.hasPrefix("k") { cents *= 1000 }
        if cents < 1000 || cents > 100_000_000 { return nil }
        rest.replaceSubrange(whole, with: " ")
        return GoalWish(name: name(in: rest), cents: cents, by: dated?.date)
    }

    /// « D'ici juin », « avant le 15 mars », « d'ici 6 mois », « d'ici la fin de l'année ».
    private static func deadline(_ plain: String, now: Date, calendar: Calendar) -> (date: Date, said: String)? {
        let today: Date = calendar.startOfDay(for: now)
        let month: String = "(" + DonneesText.months.map { DonneesText.fold($0) }.joined(separator: "|") + ")"
        let lead: String = "(?:d'ici|avant|pour|en)(?: a| au)?"
        if let m = DonneesText.matches("\\b(?:d'ici|dans)(?: a)? (\\d{1,2}|un|deux|trois|six) (mois|semaines?|ans?)\\b", in: plain).first {
            let count: Int = Int(m[1]) ?? ["un": 1, "deux": 2, "trois": 3, "six": 6][m[1]] ?? 0
            let unit: Calendar.Component = m[2] == "mois" ? .month : (m[2].hasPrefix("s") ? .weekOfYear : .year)
            guard count > 0, let date = calendar.date(byAdding: unit, value: count, to: today) else { return nil }
            return (date, m[0])
        }
        if let m = DonneesText.matches("\\b(?:d'ici|avant|pour)(?: a)? (?:la )?fin (?:de l'annee|d'annee)\\b", in: plain).first {
            guard let date = calendar.date(from: DateComponents(year: calendar.component(.year, from: now), month: 12, day: 31)), date > today else { return nil }
            return (date, m[0])
        }
        for (said, month, day) in [("(?:l'|cet )ete", 6, 21), ("noel", 12, 24)] {
            guard let m = DonneesText.matches("\\b\(lead) \(said)\\b", in: plain).first else { continue }
            let year: Int = calendar.component(.year, from: now)
            for each in [year, year + 1] {
                if let date = calendar.date(from: DateComponents(year: each, month: month, day: day)), date > today { return (date, m[0]) }
            }
        }
        guard let m = DonneesText.matches("\\b\(lead) (?:(?:le |la )?(\\d{1,2})(?:er)? |(?:la )?(fin|debut|mi)(?: de |[ -]))?\(month)(?: (20\\d{2}))?\\b", in: plain).first,
              let index = DonneesText.months.firstIndex(where: { DonneesText.fold($0) == m[3] }) else { return nil }
        var year: Int = Int(m[4]) ?? calendar.component(.year, from: now)
        func date() -> Date? {
            guard let first = calendar.date(from: DateComponents(year: year, month: index + 1, day: 1)) else { return nil }
            if m[2] == "fin" { return calendar.date(byAdding: DateComponents(month: 1, day: -1), to: first) }
            let day: Int = Int(m[1]) ?? (m[2] == "mi" ? 15 : 1)
            guard let result = calendar.date(byAdding: .day, value: day - 1, to: first), calendar.component(.month, from: result) == index + 1 else { return nil }
            return result
        }
        guard let first = date() else { return nil }
        if first > today { return (first, m[0]) }
        if !m[4].isEmpty { return nil }
        year += 1
        return date().map { ($0, m[0]) }
    }

    /// Enlève un bout lu sans accents d'une phrase qui les garde.
    private static func without(_ said: String, in text: String) -> String {
        guard let range = text.range(of: said, options: [.caseInsensitive, .diacriticInsensitive]) else { return text }
        return text.replacingCharacters(in: range, with: " ")
    }

    /// Ce qui reste après le montant et la date : « le permis » donne « Permis ».
    private static func name(in rest: String) -> String {
        let options: String.CompareOptions = [.regularExpression, .caseInsensitive]
        var text: String = rest.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        let verb: String = "^\\s*(?:mon |nouvel |j'ai (?:un |comme )?|je (?:veux|voudrais|dois|vais) |j'aimerais |(?:il )?faut que je |j'essaie d[e'] ?)*"
        text = text.replacingOccurrences(of: verb + "(?:m'|me )?(?:objectif|[ée]conomis\\w*|j'[ée]conomise|[ée]pargn\\w*(?! logement)|mettre? de c[ôo]t[ée]|mette de c[ôo]t[ée])?\\s*(?:de |d'|:)?\\s*", with: "", options: options)
        text = text.replacingOccurrences(of: "\\b(?:de c[ôo]t[ée]|d'[ée]conomies?|d'[ée]pargne)\\b", with: " ", options: options)
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " ,:;"))
        for _ in 0..<3 { text = text.replacingOccurrences(of: "^(?:pour |de |du |des |me |m'|payer |acheter |passer |avoir |le |la |les |l'|un |une |mon |ma |mes )", with: "", options: options) }
        text = text.replacingOccurrences(of: "\\s(?:pour|de|d'|et|en|à|a)$", with: "", options: options).trimmingCharacters(in: .whitespaces)
        if text.count < 2 || text.count > 40 { return plainName }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
