import Foundation

/// Ce qu'un contrat de travail dit. Un champ nil n'a pas été trouvé : on ne devine pas.
struct ContractReading: Equatable {
    var kind: ContractKind? = nil
    var employer: String? = nil
    var start: Date? = nil
    var end: Date? = nil
    var weeklyHours: Double? = nil
    var hourlyRate: Double? = nil
    var trialDays: Int? = nil
    /// Fin de la période d'essai quand le contrat donne sa durée et son début.
    var trialEnd: Date? = nil
    var idcc: Int? = nil
    /// Nom de la convention collective quand son numéro n'est pas écrit.
    var convention: String? = nil
    /// Points de `ContratDocs.checklist` dont le contrat parle.
    var present: Set<String> = []
    /// « Contrat de travail », « Contrat de mission »… écrit en tête.
    var hasTitle: Bool = false

    /// Assez de signes pour dire que c'est bien un contrat, et pas une affiche ou une fiche de paie.
    var isContract: Bool {
        // Un extra ou un stage tient en cinq lignes : le titre, la date, et le taux ou les heures suffisent.
        if hasTitle && start != nil && (weeklyHours != nil || hourlyRate != nil) { return true }
        return present.count >= (hasTitle ? 2 : 4) && (start != nil || weeklyHours != nil || hourlyRate != nil)
    }

    var hasValues: Bool { return hourlyRate != nil || weeklyHours != nil || start != nil || end != nil }
}

/// Lit le texte d'un contrat (photo, scan ou PDF). Pur.
enum ContractReader {
    static func read(_ lines: [OCRTextLine], calendar: Calendar) -> ContractReading {
        return read(text: PayslipReader.plainText(lines), calendar: calendar)
    }

    static func read(text raw: String, calendar: Calendar) -> ContractReading {
        let text: String = folded(raw)
        var result: ContractReading = ContractReading()
        result.kind = kind(text)
        result.employer = employer(raw)
        let dates: (start: Date?, end: Date?) = self.dates(text, calendar: calendar)
        result.start = dates.start
        result.end = result.kind == .cdi ? nil : dates.end
        let monthly: Double? = monthlyHours(text)
        result.weeklyHours = weekly(text) ?? monthly.flatMap { (hours: Double) -> Double? in weekly(fromMonth: hours) }
        let base: Double? = monthly ?? result.weeklyHours.map { (hours: Double) -> Double in hours * 52 / 12 }
        result.hourlyRate = rate(text, monthlyHours: base)
        let trial: (count: Int, unit: Calendar.Component)? = self.trial(text) ?? weeklyTrial(text, start: result.start, end: result.end, calendar: calendar)
        result.trialDays = trial.map { $0.unit == .month ? $0.count * 30 : $0.count }
        if let start = result.start, let trial = trial {
            // « Un mois » se compte de date à date : du 1er septembre au 30 septembre.
            result.trialEnd = calendar.date(byAdding: trial.unit, value: trial.count, to: start).flatMap { calendar.date(byAdding: .day, value: -1, to: $0) }
        }
        result.idcc = number(text, "idcc ?(?:n[°o]? ?)?:? ?(\\d{1,4})\\b").map { Int($0) }
        if result.idcc == nil { result.convention = convention(raw) }
        result.present = present(text, result)
        result.hasTitle = position(text, title).map { $0 < 400 } ?? false
        return result
    }

    private static let title: String = "contrat (?:de travail|de mission|d.apprentissage|de professionnalisation|d.interim|d.extra|etudiant|saisonnier|a duree|cdd|cdi|d.engagement)|convention de stage"

    /// « Convention collective nationale de la boulangerie-pâtisserie » : la suite, jusqu'à la fin de la phrase.
    private static func convention(_ raw: String) -> String? {
        let pattern: String = "[Cc][Oo][Nn][Vv][Ee][Nn][Tt][Ii][Oo][Nn]\\s+[Cc][Oo][Ll][Ll][Ee][Cc][Tt][Ii][Vv][Ee](?:\\s+[Nn]ationale)?(?:\\s+(?:applicable|étendue))?\\s*:?\\s*(?:de la |de l.|du |des |de |d.)?([^.;:(\\n]{4,90})"
        guard let name = groups(pattern, raw)?[1].trimmingCharacters(in: CharacterSet(charactersIn: " ,-«»\"")), name.count >= 4 else { return nil }
        return name
    }

    // MARK: Type et employeur

    private static func kind(_ text: String) -> ContractKind? {
        // Le titre d'abord : un CDI peut citer « durée déterminée » plus loin.
        let words: [(ContractKind, String)] = [
            (.apprentissage, "contrat d.apprentissage|contrat de professionnalisation"), (.stage, "convention de stage"),
            (.interim, "contrat de mission|travail temporaire|contrat d.interim"), (.saisonnier, "contrat (?:de travail )?(?:a caractere )?saisonnier|caractere saisonnier|emploi saisonnier"),
            (.cdd, "duree determinee|\\bcdd\\b"), (.cdi, "duree indeterminee|\\bcdi\\b")
        ]
        let found: [(ContractKind, Int)] = words.compactMap { (kind: ContractKind, pattern: String) -> (ContractKind, Int)? in
            return position(text, pattern).map { (kind, $0) }
        }
        guard let first = found.min(by: { $0.1 < $1.1 }) else { return nil }
        // « Contrat à durée déterminée » suivi de « saisonnier » : le motif est plus précis.
        if first.0 == .cdd, found.contains(where: { $0.0 == .saisonnier }) { return .saisonnier }
        return first.0
    }

    /// Un nom propre : « SUPERETTE DU CANAL », « Le Bistrot du Port ».
    private static let name: String = "((?:[A-ZÀ-Ý0-9][\\w&'’.\\-]*)(?: (?:(?:de|du|des|la|le|les|et|d'|&)\\b ?)*[A-ZÀ-Ý0-9][\\w&'’.\\-]*){0,5})"

    /// « La société SUPERETTE DU CANAL, SAS au capital de… », « La SARL Burger… », « Le Domaine des Pins SAS engage… », « Entre CoursPlus et… »
    private static func employer(_ raw: String) -> String? {
        let forms: String = "(?:SAS|SARL|SASU|EURL|SNC|SA)"
        let opening: String = "(?:[Ll]a [Ss]oci[ée]t[ée]|\\bSoci[ée]t[ée]|[Ll].[Ee]ntreprise|[Ll].[Aa]ssociation|[Ee]mployeur ?:|[Ee]ntreprise de travail temporaire ?:|[Ee]ntreprise ?:|[ÉE]tablissement ?:|[Oo]rganisme d.accueil ?:|E[Nn][Tt][Rr][Ee] ?:?\\s+(?=" + forms + " )|\\b[Ll][Aa] (?=" + forms + " )|[Rr]aison sociale ?:|LA SOCI[EÉ]T[EÉ]|\\bSOCI[EÉ]T[EÉ]|L.ENTREPRISE)\\s*(?:[Dd][ée]nomm[ée]e\\s*)?:?\\s*[«\"]?\\s*"
        let patterns: [String] = [opening + name, name + ",? " + forms + ",? (?:vous )?(?:engage|embauche|recrute)\\b", "\\b[Ee]ntre\\s+([A-ZÀ-Ý][\\w&'’.\\-]*(?: [A-ZÀ-Ý][\\w&'’.\\-]*){0,3}) et "]
        guard let name = patterns.lazy.compactMap({ groups($0, raw)?[1] }).first?.trimmingCharacters(in: CharacterSet(charactersIn: " .,-")) else { return nil }
        // « La Société SAS » : la forme juridique n'est pas un nom.
        let legal: Set<String> = ["SAS", "SARL", "SA", "SASU", "EURL", "SNC"]
        let kept: [Substring] = name.split(separator: " ").filter { !legal.contains(String($0).uppercased()) }
        let clean: String = kept.joined(separator: " ")
        guard clean.count >= 2 else { return nil }
        if clean != clean.uppercased() { return clean }
        let small: Set<String> = ["De", "Du", "Des", "La", "Le", "Les", "Et", "Aux", "Au"]
        return clean.capitalized.split(separator: " ").enumerated().map { $0.offset > 0 && small.contains(String($0.element)) ? $0.element.lowercased() : String($0.element) }
            .joined(separator: " ")
    }

    // MARK: Dates

    private static let months: [String] = ["janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet", "aout", "septembre", "octobre", "novembre", "decembre"]
    private static var day: String {
        return "(?:(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche) )?(\\d{1,2})(?:er)?(?: (" + months.joined(separator: "|") + ") | ?[/.-] ?(\\d{1,2}) ?[/.-] ?)(\\d{4}|\\d{2})\\b"
    }

    private static func dates(_ text: String, calendar: Calendar) -> (start: Date?, end: Date?) {
        // Les deux dates en toutes lettres passent avant « du … au … » : en apprentissage, c'est celui de la première année.
        if let first = groups("date de debut(?: [a-z' ]{1,50})? ?:? ?" + day, text).flatMap({ date(Array($0[1...4]), calendar) }),
           let last = groups("date de fin(?: [a-z' ]{1,60})? ?:? ?" + day, text).flatMap({ date(Array($0[1...4]), calendar) }), last > first { return (first, last) }
        if let m = groups("\\bdu " + day + ",?(?: inclus)? (?:au|jusqu.au) " + day, text) {
            return (date(Array(m[1...4]), calendar), date(Array(m[5...8]), calendar))
        }
        // Un extra d'un soir : la date écrite est le début et la fin.
        if position(text, "\\bextra\\b|d.usage\\b") != nil, let one = groups("\\bdate ?: ?" + day, text).flatMap({ date(Array($0[1...4]), calendar) }) { return (one, one) }
        let before: String = "(?:a compter du|a partir du|prend(?:ra)? effet (?:le|au|a compter du)|debut(?:era|e)?(?: du contrat)? ?(?:le|:)|date d.embauche ?:?|date de debut(?: [a-z' ]{1,50})? ?:?|debut du contrat ?:?|entree en fonctions? ?(?:le|:)?|embauchee?(?: a compter)? (?:du|le)|engagee?(?: a compter)? (?:du|le)) ?"
        let after: String = "(?:jusqu.au|prend(?:ra)? fin le|se termin(?:e|era) le|date de fin(?: [a-z' ]{1,60})? ?:?|fin du contrat ?:?|terme (?:le|du contrat ?:?|fixe au)|echeance ?(?:le|:)|au plus tard le) ?"
        return (groups(before + day, text).flatMap { date(Array($0[1...4]), calendar) }, groups(after + day, text).flatMap { date(Array($0[1...4]), calendar) })
    }

    private static func date(_ parts: [String], _ calendar: Calendar) -> Date? {
        guard let d = Int(parts[0]), let y = Int(parts[3]), d >= 1, d <= 31 else { return nil }
        let month: Int? = parts[1].isEmpty ? Int(parts[2]) : months.firstIndex(of: parts[1]).map { $0 + 1 }
        guard let m = month, m >= 1, m <= 12 else { return nil }
        let year: Int = y < 100 ? 2000 + y : y
        guard year >= 2000, year <= 2100 else { return nil }
        let made: Date? = calendar.date(from: DateComponents(year: year, month: m, day: d))
        // Le 31 avril n'existe pas : mal lu.
        return made.flatMap { calendar.component(.day, from: $0) == d ? $0 : nil }
    }

    // MARK: Heures et taux

    private static func weekly(_ text: String) -> Double? {
        let amount: String = "(?<![\\d,.])(\\d{1,2} ?h ?\\d{2}|\\d{1,2} ?heures?(?: et)? \\d{1,2} ?min(?:utes?)?|\\d{1,2}(?:[,.]\\d{1,2})?)"
        let patterns: [String] = [
            // Un avenant : « portée de 10 heures à 14 heures ».
            "(?:hebdomadaire|semaine)[^.]{0,80}?(?:portee?|passee?|augmentee?|ramenee?|reduite?) (?:de [^.]{1,20}? )?a " + amount + " ?(?:h\\b|heures?)",
            amount + " ?(?:h|heures?)?(?: de travail)?(?: effectif)? ?(?:par semaine|hebdomadaires?|/ ?semaine)",
            "(?:duree|horaire)s?(?: de travail)?(?: est)?(?: fixee?)?(?: a)?[^.\\d]{0,20}hebdo(?:madaire)?\\b[^.\\d]{0,60}" + amount + " ?(?:h\\b|heures?)?"
        ]
        for pattern in patterns {
            guard let m = groups(pattern, text) else { continue }
            let value: Double? = hours(m[1])
            if let v = value, v >= 1, v <= 48 { return v }
        }
        return nil
    }

    private static func monthlyHours(_ text: String) -> Double? {
        let amount: String = "(?<![\\d,.])(\\d{2,3}(?:[,.]\\d{1,2})?) ?"
        let after: String = amount + "(?:h|heures?)(?: de travail)?(?: effectif)? (?:par mois|mensuelles?)"
        let before: String = "(?:duree mensuelle|horaire mensuel|volume mensuel|heures mensuelles)[^.\\d]{0,60}" + amount + "(?:h\\b|heures?)"
        return number(text, after) ?? number(text, before)
    }

    /// 52 semaines sur 12 mois, à la demi-heure.
    private static func weekly(fromMonth hours: Double) -> Double? {
        let exact: Double = hours * 12 / 52
        let rounded: Double = (exact * 2).rounded() / 2
        return rounded >= 1 && rounded <= 48 ? rounded : nil
    }

    /// « 17,5 », « 17h30 », « 9 heures 30 minutes »
    private static func hours(_ raw: String) -> Double? {
        let text: String = raw.replacingOccurrences(of: "heures?(?: et)?", with: "h", options: .regularExpression).replacingOccurrences(of: "min(?:utes?)?", with: "", options: .regularExpression)
        let parts: [String] = text.split(separator: "h").map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.count == 2, let h = Double(parts[0]), let m = Double(parts[1]) { return h + m / 60 }
        return decimal(text)
    }

    private static func rate(_ text: String, monthlyHours: Double?) -> Double? {
        let money: String = "(?<![\\d,.])(\\d{1,2}[,.]\\d{2,4}) ?(?:€|euros?|eur)"
        let patterns: [String] = [
            "taux(?: horaire)?(?: brut)?[^.\\d]{0,40}" + money,
            "(?:remuneration|salaire)[^.\\d]{0,40}horaire[^.\\d]{0,40}" + money,
            money + " ?(?:bruts?)? ?(?:de l.heure|par heure|/ ?h(?:eure)?\\b|l.heure|horaires?)(?: bruts?)?",
            // « 18 € brut de l'heure », sans centimes.
            "(?<![\\d,.])(\\d{1,2}) ?(?:€|euros?|eur) ?(?:bruts?)? ?(?:de l.heure|par heure|/ ?h(?:eure)?\\b|l.heure)"
        ]
        for pattern in patterns {
            if let v = number(text, pattern), v >= 5, v <= 100 { return v }
        }
        // Salaire du mois divisé par les heures du mois.
        guard let hours = monthlyHours, hours > 0,
              let m = groups("(?:remuneration|salaire)[^.]{0,80}?(?<![\\d,.])(\\d{1,2}[ .]?\\d{3}[,.]\\d{2}|\\d{3}[,.]\\d{2}) ?(?:€|euros?|eur)", text),
              let gross = decimal(m[1]) else { return nil }
        let value: Double = (gross / hours * 100).rounded() / 100
        return value >= 5 && value <= 100 ? value : nil
    }

    // MARK: Période d'essai

    private static let counts: [String: Int] = ["un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "six": 6, "sept": 7, "huit": 8, "dix": 10, "quinze": 15]

    private static func trial(_ text: String) -> (count: Int, unit: Calendar.Component)? {
        // « 1 jour par semaine, soit 2 jours » : c'est le total qui compte.
        if let m = groups("essai[^.]{0,80}?\\bjours? par semaine[^.]{0,60}?\\bsoit (\\d{1,2}) jours?\\b", text), let count = Int(m[1]) { return (count, .day) }
        if position(text, "essai[^.]{0,80}?\\bjours? (?:ouvres? |calendaires? |travailles? )?par semaine") != nil { return nil }
        guard let m = groups("(?:(?:periode|temps) d.essai|\\bessai ?:|\\bessai de\\b)[^.]{0,60}?\\b(\\d{1,3}|" + counts.keys.sorted(by: >).joined(separator: "|") + ")(?: \\(\\w+\\))? (jours?|semaines?|mois)\\b", text),
              let count = Int(m[1]) ?? counts[m[1]], count > 0 else { return nil }
        if m[2].hasPrefix("j") { return count <= 120 ? (count, .day) : nil }
        if m[2].hasPrefix("s") { return count <= 16 ? (count * 7, .day) : nil }
        return count <= 8 ? (count, .month) : nil
    }

    /// CDD, « un jour par semaine » : compté sur la durée du contrat, au plus deux semaines jusqu'à six mois, un mois au-delà
    /// (Code du travail, article L1242-10).
    private static func weeklyTrial(_ text: String, start: Date?, end: Date?, calendar: Calendar) -> (count: Int, unit: Calendar.Component)? {
        guard position(text, "essai[^.]{0,80}?\\bjours? (?:ouvres? |calendaires? |travailles? )?par semaine") != nil, let start = start, let end = end,
              let days = calendar.dateComponents([.day], from: start, to: end).day, days >= 6,
              let limit = calendar.date(byAdding: .month, value: 6, to: start) else { return nil }
        let weeks: Int = (days + 1) / 7
        if end >= limit { return weeks >= 30 ? (1, .month) : (weeks, .day) }
        return (min(weeks, 14), .day)
    }

    // MARK: Points présents

    private static func present(_ text: String, _ reading: ContractReading) -> Set<String> {
        let words: [(String, String)] = [
            ("rate", "taux horaire"), ("hours", "duree (?:hebdomadaire|mensuelle|du travail)|horaires? de travail"), ("trial", "periode d.essai"),
            ("pause", "\\bpauses?\\b"), ("notice", "delai de prevenance|planning[^.]{0,80}(?:jours|semaines?)|modification[^.]{0,60}(?:horaires|repartition)[^.]{0,80}jours"),
            ("leaveNotice", "\\bpreavis\\b"), ("cddEnd", "(?:indemnite|prime) de (?:fin de contrat|precarite)"),
            ("maxHours", "durees? maximales?|(?:48|44|10) heures (?:par|sur)"), ("convention", "convention collective|\\bidcc\\b"),
            ("leave", "conges? payes?|jours ouvrables"), ("premium", "majorations?|majorees?")
        ]
        var found: Set<String> = Set(words.filter { position(text, $0.1) != nil }.map { $0.0 })
        if reading.hourlyRate != nil { found.insert("rate") }
        if reading.weeklyHours != nil { found.insert("hours") }
        return found
    }

    // MARK: Texte

    private static func folded(_ text: String) -> String {
        return text.replacingOccurrences(of: "[\\s\u{00A0}\u{202F}]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "’", with: "'")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
    }

    private static func decimal(_ text: String) -> Double? {
        let compact: String = text.replacingOccurrences(of: " ", with: "")
        guard let mark = compact.lastIndex(where: { $0 == "," || $0 == "." }) else { return Double(compact) }
        return Double(compact[..<mark].filter { $0.isNumber } + "." + compact[compact.index(after: mark)...])
    }

    private static func number(_ text: String, _ pattern: String) -> Double? {
        return groups(pattern, text).flatMap { decimal($0[1]) }
    }

    private static func position(_ text: String, _ pattern: String) -> Int? {
        return text.range(of: pattern, options: .regularExpression).map { text.distance(from: text.startIndex, to: $0.lowerBound) }
    }

    private static func groups(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { (i: Int) -> String in
            guard let r = Range(m.range(at: i), in: text) else { return "" }
            return String(text[r])
        }
    }
}
