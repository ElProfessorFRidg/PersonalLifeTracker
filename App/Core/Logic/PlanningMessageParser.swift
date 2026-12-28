import Foundation

/// Horaires écrits dans un message : une liste par jour, une phrase (« tu bosses samedi 10h 18h »), des dates, « demain ».
/// Pur : rien n'est ajouté au planning ici, chaque créneau reste à vérifier.
enum PlanningMessageParser {
    struct Entry: Identifiable {
        let id: Int
        let day: Date
        let ranges: [ShiftTimeRange]
        /// « samedi prochain » peut vouloir dire deux samedis : à regarder avant d'enregistrer.
        var isGuessed: Bool = false
        /// « 14h-18h ou 15h-19h » : l'autre plage proposée.
        var other: ShiftTimeRange? = nil
    }

    struct Result {
        var entries: [Entry] = []
        /// Lignes avec une heure dont rien n'a été tiré. Une formule de politesse n'y est pas.
        var skippedLines: [String] = []
        /// Lundi de la semaine lue, quand le message ou la date du jour l'a déplacée.
        var week: Date? = nil
        /// Prénoms du message quand il parle de plusieurs personnes et qu'aucune n'est toi.
        var people: [String] = []
        /// « Pas besoin de toi samedi », « samedi repos » : jours sans taf, écrits noir sur blanc.
        var cancelled: [Date] = []
        /// Semaine à recopier où rien n'est noté.
        var emptySource: Date? = nil
        /// « Tous les samedis » : ces créneaux s'ajoutent, ils ne disent rien du reste de la semaine.
        var isRepeated: Bool = false
        /// « Tous les samedis » sans date de fin : le nombre de semaines est supposé.
        var isOpenEnded: Bool = false
        /// « 14h-fermeture » : l'heure vient de tes autres créneaux.
        var isHabit: Bool = false
        /// « Semaine A, semaine B » : rien ne dit laquelle est la semaine en cours.
        var isLetterGuessed: Bool = false
    }

    /// `guessesWeek` : la semaine affichée n'a pas été choisie, « lundi » écrit un mercredi veut dire lundi prochain.
    /// `known` : créneaux déjà notés, pour « mêmes horaires que la semaine dernière ».
    /// « 2main », « dmain », « ajd » : le jour écrit en SMS.
    static func spelled(_ raw: String) -> String {
        var text: String = sameDays(weekFirst(withoutThanks(withoutNamedSam(withoutStreetDates(oneNight(raw))))))
        for (pattern, word) in [("(?i)\\bapr[eè]s[- ](?:2|d)main\\b", "après-demain"), ("(?i)\\b(?:2main|dmain|2m1|dm1)\\b", "demain"), ("(?i)\\b(?:ajd|ajrd|ojd|auj)\\b", "aujourd'hui"),
                                // « Lun. 18/01 » : le point ne coupe pas le jour de sa date.
                                ("(?i)(?<![\\d\\p{L}] |\\p{L}|\\d)\\b(lun|mar|mer|jeu|ven|sam|dim)\\.\\s*(?=\\d{1,2}\\s?/)", "$1 "),
                                // « Horaires d'ouverture : lundi au samedi 9h-19h30 », « le magasin est ouvert de 9h à 20h » : ceux du magasin, pas les tiens.
                                ("(?i)(\\b(?:horaires?\\s+d['’]ouverture|(?:magasin|resto|restaurant|boutique|bar)\\s+(?:est\\s+|sera\\s+)?ouver(?:t|te)|(?:magasin|resto|restaurant|boutique|bar)\\s+ouvre)\\b(?:(?!\\b(?:tu|toi|vous|je|on|t['’])\\b)[^\\n\\d.,;!]){0,40}?)(?:de\\s+|à\\s+)?\\d{1,2}\\s?(?:h|:)\\s?(?:[0-5]\\d)?(?:\\s?(?:-|–|→|/|à|a)\\s?\\d{1,2}\\s?(?:h|:)?\\s?(?:[0-5]\\d)?)?", "$1"),
                                // « 18.01. 08:00-16:30 » : une date écrite avec des points.
                                ("(?m)^([^\\p{L}\\d\\n]*\\d{1,2})\\.(0\\d|1[0-2])\\.(?=[ \\t]+\\S)", "$1/$2 :"),
                                // « Total semaine 16:00 », « Repos 0:00 » : rien à relire.
                                ("(?im)^(\\W*total)\\b[^\\d\\n]*\\d{1,3}(?: ?[:h] ?\\d{0,2})?[ \\t]*(?:heures?)?[ \\t]*$", "$1"), ("(?i)\\b(repos|off|rh|cp)[ \\t]+0{1,2} ?[:h] ?(?:00)?(?!\\d)", "$1"),
                                // « Jeudi 24/12 » seul sur sa ligne : personne ne bosse de 24 h à 12 h.
                                ("(?im)^(\\W*(?:lun|mar|mer|jeu|ven|sam|dim)[a-z]*\\.?)\\s+(?=(?:1[3-9]|2\\d|3[01])\\s?/\\s?1[0-2]\\s*:?\\s*$)", "$1 le ")] {
            text = text.replacingOccurrences(of: pattern, with: word, options: .regularExpression)
        }
        text = bothDays(text)
        text = wholeWeek(withoutLengths(numberedDays(text)))
        text = nextDays(text.replacingOccurrences(of: "(?i)\\b(repos|off)\\s+le\\s+lendemain\\b", with: "le lendemain $1", options: .regularExpression))
        return rangesInWords(dayList(spans(halfDays(lengths(early(lengthsInBrackets(columns(weekEnds(legend(englishMonths(text)))))))))))
    }

    /// « Nuit du 14 au 15 », « nuit de lundi à mardi » : une seule nuit, celle du 14.
    static func oneNight(_ text: String) -> String {
        guard text.range(of: "nuit", options: .caseInsensitive) != nil else { return text }
        let names: String = DonneesText.weekdays.joined(separator: "|")
        let months: String = DonneesText.months.joined(separator: "|") + "|fevrier|aout|decembre"
        guard let regex = try? NSRegularExpression(pattern: "(?i)(?<!de )\\bnuit (?:du |de )(?:(\\d{1,2})(?:er)?( (?:\(months)))? au (\\d{1,2})(?:er)?( (?:\(months)))?|(\(names)) (?:au|à|a) (\(names)))\\b") else { return text }
        var result: String = text
        for found in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            func part(_ index: Int) -> String { return Range(found.range(at: index), in: text).map { String(text[$0]) } ?? "" }
            guard let whole = Range(found.range, in: result) else { continue }
            if let first = Int(part(1)), let last = Int(part(3)), last == first + 1 || last == 1 && first >= 28 {
                result.replaceSubrange(whole, with: "nuit le \(first)\(part(2).isEmpty && last > first ? part(4) : part(2))")
            } else if let first = DonneesText.weekdays.firstIndex(of: part(5).lowercased()), let last = DonneesText.weekdays.firstIndex(of: part(6).lowercased()), last == (first + 1) % 7 {
                result.replaceSubrange(whole, with: "nuit \(part(5))")
            }
        }
        return result
    }

    private static let dayNames: String = "(?:lun(?:di)?|mar(?:di)?|mer(?:credi)?|jeu(?:di)?|ven(?:d|dredi)?|sam(?:edi)?|dim(?:anche)?)"

    /// « Bonjour Sam, le 15/01 de 8h à 12h » : un prénom. « Salut, sam 10-18 » et « salut sam 10-18 » restent samedi.
    static func withoutNamedSam(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "(?i)\\b(bonjour|bonsoir|salut|slt|coucou|cc|hello|hey|bjr|yo|merci|cher|chère)[ \\t]+(sam)\\b[ \\t]*+(,|!|\\n)?+\\s*+(?!et\\b|&|/|-|\\+|puis\\b|ou\\b|\\d|matin|soir|aprem|:)"),
              let found = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let name = Range(found.range(at: 2), in: text), let whole = Range(found.range, in: text) else { return text }
        let isSet: Bool = found.range(at: 3).location != NSNotFound
        guard isSet || text[name] == "Sam" else { return text }
        // Un autre jour doit porter les heures. Sans virgule, il vient avant elles.
        let after: String = String(text[whole.upperBound...])
        let day: String = "\\b(?:\(dayNames)s?|demain|aujourd'hui|le \\d{1,2}|\\d{1,2}/\\d{1,2})\\b"
        let pattern: String = isSet ? "(?i)" + day : "(?is)^(?:(?!\\d{1,2} ?(?:h|:|-)).)*?" + day
        guard after.range(of: pattern, options: .regularExpression) != nil else { return text }
        return text.replacingCharacters(in: name, with: "")
    }

    /// « Au 14 rue du 11 novembre 1918 », « place du 14 juillet » : une adresse, pas une date.
    static func withoutStreetDates(_ text: String) -> String {
        let street: String = "rue|avenue|av\\.?|boulevard|bd|place|quai|square|impasse|esplanade|rond-point|pont|quartier"
        let months: String = "janvier|f[ée]vrier|mars|avril|mai|juin|juillet|ao[ûu]t|septembre|octobre|novembre|d[ée]cembre"
        return text.replacingOccurrences(of: "(?i)\\b(?:au )?(?:\\d{1,3}(?: bis| ter)?,? )?(?:\(street)) du \\d{1,2}(?:er)? (?:\(months))(?: 1[89]\\d\\d)?\\b", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?<!\\b[lLtTmMsS]a )(?:\\b[Aa][Uu] \\d{1,3}(?: bis| ter)?,? )?\\b(?i:\(street))(?: (?i:de la|de|du|des))?(?: (?!(?i:\(dayNames)|\(months))\\b)(?:d'|l')?\\p{Lu}[\\p{L}'\u{2019}-]+){1,3}", with: "", options: .regularExpression)
    }

    /// « Merci pour vendredi, dimanche 10-18 » : vendredi est passé, il ne prend pas ces heures.
    static func withoutThanks(_ text: String) -> String {
        let list: String = "(?:le |ce )?(?:\(dayNames)|hier|week-?end)(?: (?:matin|soir|dernier))?(?: et (?:le )?\(dayNames))?"
        return text.replacingOccurrences(of: "(?i)\\bmerci\\b(?:[ \\t]+(?!pour\\b)\\p{L}+){0,2}[ \\t]+pour[ \\t]+\(list)(?=[ \\t]*[,.!;\\n])", with: "merci", options: .regularExpression)
    }

    /// « Vendredi 16h-20h, idem samedi et dimanche » : le mot vient avant ses jours.
    static func sameDays(_ text: String) -> String {
        let list: String = "(?:le |ce )?\(dayNames)(?:(?: ?, ?| et | & | )(?:le )?\(dayNames)\\b)*"
        guard let regex = try? NSRegularExpression(pattern: "(?i)(\\d ?h?\\d{0,2}[^\\n\\d]{0,12}?)\\b(?:idem|pareil|(?:la )?m[êe]me chose|(?:les )?m[êe]mes horaires)(?: pour| que)?[ \\t]+(\(list))\\b(?!\\.? ?\\d|[^\\n,.;]{0,12}(?:\\d ?h|repos|off))"),
              let found = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let whole = Range(found.range, in: text), let before = Range(found.range(at: 1), in: text), let days = Range(found.range(at: 2), in: text) else { return text }
        let named: String = String(text[days]).replacingOccurrences(of: "(?i)\\b(\(dayNames))\\b", with: "$1 idem", options: .regularExpression)
        return text.replacingCharacters(in: whole, with: String(text[before]) + " " + named)
    }

    /// « Semaine du 18/01 : 18: 9h-17h, 19: repos, 20: 9h-13h » : des numéros de jour. Une heure ne laisse pas d'espace après « : ».
    private static func numberedDays(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "(?i)(^|[,;:.\\n(]|\\s[-–/|])[ \\t]*(?:j ?|le )?(\\d{1,2})\\s?:[ \\t]+(?=(?:de )?\\d{1,2}\\s?(?:h|:|[-–])|repos|off|cong|rien|libre|fermeture|ouverture)") else { return text }
        let found: [NSTextCheckingResult] = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        let days: [Int] = found.compactMap { Range($0.range(at: 2), in: text).flatMap { Int(text[$0]) } }
        // Au moins deux jours qui se suivent, un seul retour au début du mois.
        guard days.count >= 2, days.count == found.count, days.allSatisfy({ (1...31).contains($0) }), zip(days, days.dropFirst()).allSatisfy({ $0 != $1 }), zip(days, days.dropFirst()).filter({ $0 > $1 }).count <= 1 else { return text }
        let first: (day: Int, month: Int)? = headerDate(text)
        var result: String = text
        for (match, day) in zip(found, days).reversed() {
            guard let whole = Range(match.range, in: text) else { continue }
            // Le mois en lettres : « 19/1 » se lirait de 19 h à 1 h.
            let month: String = first.map { " " + DonneesText.months[(day < $0.day ? $0.month % 12 : $0.month - 1)] } ?? ""
            result.replaceSubrange(whole, with: "\nle \(day)\(month) ")
        }
        // Le titre « du 18 au 24 janvier » ne donne plus les heures de la première ligne à toute la période.
        let names: String = DonneesText.months.joined(separator: "|") + "|fevrier|aout|decembre"
        return result.replacingOccurrences(of: "(?i)^([^\n]*?)\\bdu \\d{1,2}(?:er)?(?: (?:\(names))| ?/ ?\\d{1,2})? au \\d{1,2}(?:er)?(?: ?/ ?\\d{1,2}| (?:\(names)))?(?: 20\\d{2})?", with: "$1", options: .regularExpression)
    }

    /// « Semaine du 18/01 », « du 18 au 24 janvier » : le premier jour, avec son mois.
    private static func headerDate(_ text: String) -> (day: Int, month: Int)? {
        let folded: String = DonneesText.fold(text)
        if let found = DonneesText.matches("\\bdu (\\d{1,2})\\s?/\\s?(\\d{1,2})\\b", in: folded).first, let day = Int(found[1]), let month = Int(found[2]), (1...31).contains(day), (1...12).contains(month) { return (day, month) }
        let names: [String] = DonneesText.months.map { DonneesText.fold($0) }
        guard let found = DonneesText.matches("\\bdu (\\d{1,2})(?:er)?(?: (\(names.joined(separator: "|"))))?(?: au \\d{1,2} (\(names.joined(separator: "|"))))?\\b", in: folded).first, let day = Int(found[1]), (1...31).contains(day) else { return nil }
        if let index = names.firstIndex(of: found[2]) { return (day, index + 1) }
        guard let index = names.firstIndex(of: found[3]), let last = DonneesText.matches(" au (\\d{1,2}) ", in: folded).first.flatMap({ Int($0[1]) }) else { return nil }
        // « Du 28 au 3 février » commence en janvier.
        return (day, last < day ? (index + 11) % 12 + 1 : index + 1)
    }

    /// « Ce week-end 10h-18h » : samedi et dimanche. Avec un des deux jours écrit, ou un repos, la phrase dit déjà lequel.
    private static func bothDays(_ text: String) -> String {
        return text.components(separatedBy: "\n").map { (line: String) -> String in
            let folded: String = DonneesText.fold(line)
            guard (1...2).contains(ScheduleTextParser.parseRanges(in: line).count),
                  folded.range(of: "\\b(?:lun|mar|mer|jeu|ven|sam|dim)(?:di|credi|dredi|edi|anche)?s?\\b|\\b(?:demain|repos|off|sauf|bon|ou|prochain|sur deux|tous|chaque|week[- ]?ends|\\d{1,2} (?:janv|fevr|mars|avr|mai|juin|juil|aout|sept|oct|nov|dec)|(?:du|le) \\d)", options: .regularExpression) == nil,
                  let range = line.range(of: "(?i)\\b(?:tout\\s+)?(?:(?:ce|le)\\s+)?(?:week[- ]?end|we)\\b", options: .regularExpression) else { return line }
            return line.replacingCharacters(in: range, with: "samedi et dimanche")
        }.joined(separator: "\n")
    }

    /// « Lundi de la semaine pro 9h-13h » : la semaine d'abord, puis son jour.
    private static func weekFirst(_ text: String) -> String {
        return text.replacingOccurrences(of: "(?i)\\b(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche) (?:de |dans )?(?:la )?(?:semaine (?:prochaine|pro|suivante)\\b|semaine d['\u{2019}]apr[eè]s)", with: "la semaine prochaine $1", options: .regularExpression)
    }

    /// « La semaine prochaine tu es du matin 6h-14h » : sans jour nommé, du lundi au vendredi.
    private static func wholeWeek(_ text: String) -> String {
        let folded: String = DonneesText.fold(text)
        guard ScheduleTextParser.parseRanges(in: text).count == 1, !text.contains("?"),
              folded.range(of: "\\b(?:semaine|sem)\\s+(?:prochaine|pro|suivante)\\b|\\bprochaine\\s+semaine\\b", options: .regularExpression) != nil,
              folded.range(of: "\\b(?:lun|mar|mer|jeu|ven|sam|dim)(?:di|credi|dredi|edi|anche)?s?\\b|\\b(?:demain|soir|aujourd|jours?|week|weekend|we|toute|ferme|sinon|le \\d|du \\d)|\\d/\\d{1,2}(?!\\s?h)", options: .regularExpression) == nil,
              let range = text.range(of: "(?i)(?:de\\s+)?\\d{1,2}\\s?(?:h|:|-|–)", options: .regularExpression) else { return text }
        return text.replacingCharacters(in: range.lowerBound..<range.lowerBound, with: "du lundi au vendredi ")
    }

    /// « 09:00 - 14:00 », puis « 5h00 » sur sa ligne : la durée du créneau, déjà comptée.
    private static func withoutLengths(_ text: String) -> String {
        guard text.range(of: "(?m)^\\s*\\d{1,2}\\s?[hH]\\s?\\d{0,2}\\s*$", options: .regularExpression) != nil else { return text }
        var length: Int? = nil
        let lines: [String] = text.components(separatedBy: "\n").map { (line: String) -> String in
            if let range = ScheduleTextParser.parseRanges(in: line).last {
                length = range.endMinutes - range.startMinutes + (range.crossesMidnight && range.endMinutes <= range.startMinutes ? 24 * 60 : 0)
                return line
            }
            guard let whole = length, let found = DonneesText.matches("^\\s*(\\d{1,2})\\s?[hH]\\s?(\\d{0,2})\\s*$", in: line).first, found.count > 2, let hours = Int(found[1]) else { return line }
            let said: Int = hours * 60 + (Int(found[2]) ?? 0)
            return (0...60).contains(whole - said) ? "-" : line
        }
        return lines.joined(separator: "\n")
    }

    /// « Vendredi 14h-22h et le lendemain 10h-16h » : samedi. « 9 heures le lendemain » finit une nuit, le jour ne change pas.
    private static func nextDays(_ text: String) -> String {
        let names: [String] = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
        guard let regex = try? NSRegularExpression(pattern: "(?i)\\b(\(names.joined(separator: "|")))(?:\\s+(\\d{1,2})(?![\\d:hH/-]))?((?:(?!\\b(?:\(names.joined(separator: "|")))\\b)[^\\n]){0,60}?)\\b(?:le|du)\\s+lendemain(?=\\s*:?\\s*(?:de\\s+)?\\d{1,2}\\s?(?:h|:|-|–|/)|\\s*:?\\s*(?:repos|off)\\b)") else { return text }
        var result: String = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: text), let said = Range(match.range(at: 1), in: text), let between = Range(match.range(at: 3), in: text),
                  let index = names.firstIndex(of: text[said].lowercased()) else { continue }
            // « Vendredi 22 » donne samedi 23. En fin de mois, le nom suffit.
            let date: Int? = Range(match.range(at: 2), in: text).flatMap { Int(text[$0]) }.flatMap { $0 < 28 ? $0 + 1 : nil }
            result.replaceSubrange(whole, with: text[whole.lowerBound..<between.upperBound] + names[(index + 1) % 7] + (date.map { " \($0)" } ?? ""))
        }
        return result
    }

    /// « Sat 16 Jan 14:00-22:00 » : le mois anglais des applis de planning. « Jan 16 » se remet à l'endroit.
    private static func englishMonths(_ text: String) -> String {
        let names: [(english: String, french: String)] = [("jan(?:uary)?", "janvier"), ("feb(?:ruary)?", "février"), ("march", "mars"), ("apr(?:il)?", "avril"), ("may", "mai"), ("june?", "juin"),
                                                          ("july?", "juillet"), ("aug(?:ust)?", "août"), ("sep(?:tember)?", "septembre"), ("october", "octobre"), ("november", "novembre"), ("dec(?:ember)?", "décembre")]
        if text.range(of: "(?i)\\b(?:jan(?!v)|feb|march|apr|may|june?\\b|july?\\b|aug|sep\\b|sept?ember|october|november|dec\\b|december)", options: .regularExpression) == nil { return text }
        return names.reduce(text) { (line: String, one: (english: String, french: String)) -> String in
            line.replacingOccurrences(of: "(?i)(\\d{1,2})(?:st|nd|rd|th)?\\s+\(one.english)\\b\\.?", with: "$1 " + one.french, options: .regularExpression)
                .replacingOccurrences(of: "(?i)\\b\(one.english)\\.?\\s+(\\d{1,2})(?:st|nd|rd|th)?\\b(?!\\s?(?:h|:))", with: "$1 " + one.french, options: .regularExpression)
        }
    }

    private static let bracketPattern: NSRegularExpression? = try? NSRegularExpression(
        pattern: "(?i)(?<!\\d[h:]\\d{0,2}\\s?(?:à|a)?\\s?)(?<![-–/]\\s?)(?<![\\d:])(\\d{1,2})\\s?[h:]\\s?([0-5]\\d)?\\s*\\(\\s*(\\d{1,2})\\s?h(?:eures?)?\\s?([0-5]\\d)?\\s*\\)")

    /// « Samedi à 14:00 (8 h) » : le début et la durée. « 14h-22h (8h) » a déjà sa fin.
    private static func lengthsInBrackets(_ text: String) -> String {
        guard let regex = bracketPattern else { return text }
        var result: String = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            func number(_ group: Int) -> Int? { return Range(match.range(at: group), in: text).flatMap { Int(text[$0]) } }
            guard let whole = Range(match.range, in: text), let start = number(1), let hours = number(3), (0...23).contains(start), (2...12).contains(hours) else { continue }
            let from: Int = start * 60 + (number(2) ?? 0)
            let to: Int = (from + hours * 60 + (number(4) ?? 0)) % 1440
            result.replaceSubrange(whole, with: String(format: "%dh%02d-%dh%02d", from / 60, from % 60, to / 60, to % 60))
        }
        return result
    }

    private static let legendPattern: NSRegularExpression? = try? NSRegularExpression(
        pattern: "(?<![\\p{L}\\d])([A-Z][A-Z\\d]?|(?i:matin|soir|nuit|apr[eè]s-midi|aprem|ouverture|fermeture|journ[ée]e))\\s*=\\s*((?:de\\s+)?\\d{1,2}\\s?(?:h|:)?\\s?(?:\\d{2})?\\s?(?:-|–|/|à|a)\\s?\\d{1,2}\\s?(?:h|:)?(?:\\d{2})?|repos|off)(?![\\p{L}\\d])\\s*[,;]?")

    /// « 18/01 M, 19/01 S (M = 6h-14h, S = 14h-22h) » : chaque code devient ses heures.
    private static func legend(_ text: String) -> String {
        guard let regex = legendPattern else { return text }
        let found: [NSTextCheckingResult] = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        if found.isEmpty { return text }
        var hours: [(code: String, text: String)] = []
        var rest: String = text
        for match in found.reversed() {
            guard let whole = Range(match.range, in: text), let code = Range(match.range(at: 1), in: text), let said = Range(match.range(at: 2), in: text) else { continue }
            hours.append((code: String(text[code]), text: String(text[said])))
            rest.removeSubrange(whole)
        }
        rest = rest.replacingOccurrences(of: "\\(\\s*\\)", with: "", options: .regularExpression)
        // Un code suit un jour ou une date : un « M » seul reste un mardi.
        let before: String = "((?i:\\d{1,2}/\\d{1,2}|(?:lun|mar|mer|jeu|ven|sam|dim)[a-z]*\\.?(?:\\s+\\d{1,2})?|\\b[lmjvsd]\\s*\\d{1,2})\\s*:?\\s*)"
        return hours.reduce(rest) { (line: String, one: (code: String, text: String)) -> String in
            line.replacingOccurrences(of: before + one.code + "(?![\\p{L}\\d])", with: "$1" + one.text, options: one.code.count > 2 ? [.regularExpression, .caseInsensitive] : .regularExpression)
        }
    }

    private static let weekEndPattern: NSRegularExpression? = try? NSRegularExpression(
        pattern: "(?i)\\b(?:we|week[- ]?end)\\s+(?:du|des)\\s+(\\d{1,2})\\s*(-|/|&|au|et)\\s*(\\d{1,2})(?!\\s*(?:/|h|:\\d|\\d|janv|f[ée]vr|mars|avr|mai|juin|juil|ao[uû]t|sept|oct|nov|d[ée]c))")

    /// « Week-end du 23/24 » : deux jours, pas le 23 d'un mois 24.
    private static func weekEnds(_ text: String) -> String {
        guard let regex = weekEndPattern else { return text }
        var result: String = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: text), let first = Range(match.range(at: 1), in: text).flatMap({ Int(text[$0]) }), let link = Range(match.range(at: 2), in: text),
                  let last = Range(match.range(at: 3), in: text).flatMap({ Int(text[$0]) }), last == first + 1, text[link] != "/" || last > 12 else { continue }
            result.replaceSubrange(whole, with: "les \(first) et \(last)")
        }
        return result
    }

    private static let lengthPattern: NSRegularExpression? = {
        let start: String = "(\\d{1,2})\\s?h\\s?([0-5]\\d)?"
        let length: String = "(\\d{1,2})\\s?h(?:eures?)?\\s?([0-5]\\d)?"
        let after: String = "(?:à\\s+partir\\s+de|a\\s+partir\\s+de|dès|des)\\s+\(start)(?!\\s?[-–/àa]?\\s?\\d)"
        return try? NSRegularExpression(pattern: "(?i)(?<![\\d:/–-])\(length)((?:\\s+de\\s+(?:taf|boulot|travail))?\\s+[^\\n\\d]{2,24}?)\\s+\(after)|\(start)(?:\\s+(?:pendant|pour|durant)\\s+|\\s*,\\s*(?=\\d{1,2}\\s?h(?:eures?)?\\s?(?:[0-5]\\d)?\\s+(?:de|d['’])\\s*(?:taf|boulot|travail|job|service|shift|pr[ée]sence)\\b))\(length)(?!\\s?[-–/àa]?\\s?\\d)")
    }()

    private static let earlyPattern: NSRegularExpression? = try? NSRegularExpression(pattern: "(?i)(\\d{1,2})\\s?h\\s?([0-5]\\d)?\\s+pour\\s+(?:commencer\\s+(?:à|a)\\s+)?(\\d{1,2})\\s?h\\s?([0-5]\\d)?(?!\\d)")

    /// « Sois là à 9h45 pour 10h » : tu commences à 10h, pas pendant 10h.
    private static func early(_ text: String) -> String {
        guard let regex = earlyPattern else { return text }
        var result: String = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            func number(_ group: Int) -> Int { return Range(match.range(at: group), in: text).flatMap { Int(text[$0]) } ?? 0 }
            let gap: Int = number(3) * 60 + number(4) - number(1) * 60 - number(2)
            guard gap > 0, gap <= 60, let whole = Range(match.range, in: text), let start = Range(match.range(at: 3), in: text) else { continue }
            result.replaceSubrange(whole, with: String(text[start.lowerBound..<whole.upperBound]))
        }
        return result
    }

    /// « 4h samedi à partir de 9h », « samedi 9h pendant 4h » : la fin se calcule.
    private static func lengths(_ text: String) -> String {
        guard let regex = lengthPattern else { return text }
        var result: String = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            func number(_ group: Int) -> Int? { return Range(match.range(at: group), in: text).flatMap { Int(text[$0]) } }
            guard let whole = Range(match.range, in: text) else { continue }
            let isAfter: Bool = number(1) != nil
            guard let hours = number(isAfter ? 1 : 8), let start = number(isAfter ? 4 : 6), (1...12).contains(hours), (0...23).contains(start) else { continue }
            let from: Int = start * 60 + (number(isAfter ? 5 : 7) ?? 0)
            let to: Int = (from + hours * 60 + (number(isAfter ? 2 : 9) ?? 0)) % 1440
            let words: String = Range(match.range(at: 3), in: text).map { String(text[$0]) + " " } ?? ""
            result.replaceSubrange(whole, with: words + String(format: "%dh%02d-%dh%02d", from / 60, from % 60, to / 60, to % 60))
        }
        return result
    }

    /// « 2027-01-16;09:00;17:30 » : une ligne de tableur. La date se remet à l'endroit, les deux heures se relient.
    private static func columns(_ text: String) -> String {
        let clock: String = "(\\d{1,2}[:hH][0-5]\\d)(?::00)?"
        return text.replacingOccurrences(of: "(?<!\\d)(20\\d{2})-(\\d{2})-(\\d{2})(?!\\d)T?", with: "$3/$2/$1 ", options: .regularExpression)
            .replacingOccurrences(of: "(\\d{1,2}/\\d{1,2}(?:/\\d{2,4})?)\\s*[;|,]\\s*(?=\\d{1,2}[:hH]\\d{2})", with: "$1 ", options: .regularExpression)
            .replacingOccurrences(of: "(?<![-–/à\\d])\(clock)(?:\\s*[;|]\\s*|,(?=\\d))\(clock)(?!\\s*[-–/]\\s*\\d)", with: "$1-$2", options: .regularExpression)
    }

    private static let monthWords: String = "(?:janv(?:ier)?|f[ée]vr?(?:ier)?|mars|avr(?:il)?|mai|juin|juil(?:let)?|ao[uû]t|sept(?:embre)?|oct(?:obre)?|nov(?:embre)?|d[ée]c(?:embre)?)\\b\\.?"

    private static let listPattern: NSRegularExpression? = {
        let list: String = "\\d{1,2}(?:er)?(?:\\s*(?:,|\\bet\\b|&)\\s*(?:le\\s+)?\\d{1,2}(?:er)?)+"
        let after: String = "(?!\\s?(?:h|:\\d|\\d|/|-|–|à\\s?\\d))"
        return try? NSRegularExpression(pattern: "(?i)(?<![\\dh:/.,–-])(?:(\(list))\\s+(\(monthWords))|(?:(?<=\\bles )|(?<=\\ble ))(\(list))\(after))")
    }()

    private static let spanPattern: NSRegularExpression? = try? NSRegularExpression(
        pattern: "(?i)(?<![\\dh:/.,–-])(\\d{1,2})(?:er)?\\s*(?:au|–|-)\\s*(?:(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)\\s+)?(\\d{1,2})(?:er)?\\s+(\(monthWords))")

    /// « Du 15 au 22 février », écrit en janvier : le 15 est en février aussi. « Du 28 au 3 février » : le 28 est en janvier.
    private static func spans(_ text: String) -> String {
        guard let regex = spanPattern else { return text }
        var result: String = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: text), let from = Range(match.range(at: 1), in: text), let to = Range(match.range(at: 2), in: text), let month = Range(match.range(at: 3), in: text),
                  let first = Int(text[from]), let last = Int(text[to]), first >= 1, last >= 1, first != last, last <= 31,
                  let index = ScheduleTextParser.monthNumber(ModuleCatalog.normalize(String(text[month])).trimmingCharacters(in: CharacterSet(charactersIn: "."))) else { continue }
            // Le début est plus grand : c'est le mois d'avant.
            let opening: String = first < last ? String(text[month]) : DonneesText.months[(index + 10) % 12]
            if first > last, first > [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][(index + 10) % 12] { continue }
            result.replaceSubrange(whole, with: "\(first) \(opening) au \(last) \(text[month])")
        }
        return result
    }

    /// « Les 16, 23 et 30 janvier » : le mois vaut pour chaque date. Sans mois, il faut « les ».
    private static func dayList(_ text: String) -> String {
        guard let regex = listPattern else { return text }
        // « Planning février : 2, 3, 5 de 9h à 14h » : le mois se remet après les jours.
        let text: String = text.replacingOccurrences(of: "(?i)\\b(\(monthWords))\\s*:\\s*(\\d{1,2}(?:\\s*(?:,|\\bet\\b|&)\\s*\\d{1,2})+)(?![\\d:/-]|\\s?h)", with: "$2 $1", options: .regularExpression)
        var result: String = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: text), let days = Range(match.range(at: 1), in: text) ?? Range(match.range(at: 3), in: text) else { continue }
            let month: String = Range(match.range(at: 2), in: text).map { " " + text[$0] } ?? ""
            let numbers: [Int] = text[days].split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            guard numbers.allSatisfy({ (1...31).contains($0) }) else { continue }
            result.replaceSubrange(whole, with: numbers.enumerated().map { ($0.offset == 0 ? "" : "le ") + "\($0.element)" + month }.joined(separator: " et "))
        }
        return result
    }

    private static let halfDayPattern: NSRegularExpression? = try? NSRegularExpression(pattern: "(?i)(?<![\\d:])(\\d{1,2})(?::([0-5]\\d))?\\s?([ap])\\.?m\\b\\.?")

    /// « 9:00 AM - 5:00 PM » : l'heure sur vingt-quatre.
    static func halfDays(_ text: String) -> String {
        guard let regex = halfDayPattern else { return text }
        var result: String = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: text), let hour = Range(match.range(at: 1), in: text).flatMap({ Int(text[$0]) }), (1...12).contains(hour),
                  let half = Range(match.range(at: 3), in: text) else { continue }
            let minutes: String = Range(match.range(at: 2), in: text).map { String(text[$0]) } ?? "00"
            result.replaceSubrange(whole, with: "\(hour % 12 + (text[half].lowercased() == "p" ? 12 : 0))h\(minutes)")
        }
        return result
    }

    /// Ce qui se dit en mots devient une plage : « 18 heures et demie », « tu commences à 8h demain et tu finis à midi »,
    /// « arrivée 9h45, départ 18h », « 08.30-12.00 », « week-end du 21-22 nov ».
    private static let wordRules: [(pattern: String, template: String)] = {
        let time: String = "(\\d{1,2}\\s?(?:heures?|h|:)(?:\\s?\\d{2})?|midi|minuit)"
        let month: String = "((?:janv|f[ée]vr|mars|avr|mai|juin|juil|ao[uû]t|sept|oct|nov|d[ée]c)[a-zéû]*)"
        let weekday: String = "(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)"
        let day: String = "\\b(?:lun|mar(?!ch|qu)|mer(?!ci\\b)|jeu(?!ne)|ven|sam|dim|demain|apr[eè]s)"
        let first: String = "\\b(?:d[ée]but|arriv[ée]e|arrives?|arrivez|rdv|rendez-vous|commences?|d[ée]butes?|embauches?|attendue?s?|(?:[êe]tre|sois|soyez)\\s+l[àa]|ouverture|ouvres|ouvrez|viens|viendras|venir|prends?\\s+(?:ton|le|votre)\\s+(?:poste|service)|prise\\s+de\\s+(?:poste|service))\\b"
        let last: String = "\\b(?:fin|d[ée]part|sortie|finis|finit|termines?|d[ée]bauches?|repars|repart|repartez|tu\\s+pars|vous\\s+partez|fermeture|fermes|fermez)\\b"
        // Minutes rondes seulement : « 16.11 - 22.11 » reste deux dates.
        let minutes: String = "(00|15|20|25|30|35|40|45|50|55)"
        let hour: String = "\\d{1,2}\\s?(?:h|:)?\\s?(?:\\d{2})?"
        return [
            ("❌|✖️?|🚫|⛔️?", " repos "),
            // « Pas de taf cette semaine », « cette semaine tu bosses pas », tout seul : les jours qui restent.
            ("(?im)^(?![^\\n]*\\b\(weekday)s?\\b)[^\\n\\d]{0,20}?\\b(?:repos|off|pas\\s+de\\s+(?:taf|boulot|travail|shift|service|cr[ée]neau)|(?:bosses?|travailles?|taffes?|viens)\\s+pas)\\s+(?:cette|(?:pour\\s+)?le\\s+reste\\s+de\\s+la|pour\\s+la)\\s+semaine\\W*$", "repos toute la semaine"),
            ("(?im)^(?![^\\n]*\\b\(weekday)s?\\b)\\W*(?:cette|le\\s+reste\\s+de\\s+la)\\s+semaine[^\\n\\d]{0,15}?\\b(?:repos|off|pas\\s+de\\s+(?:taf|boulot|travail|shift|service|cr[ée]neau)|(?:bosses?|travailles?|taffes?|viens)\\s+pas)\\W*$", "repos toute la semaine"),
            // « Pas de taf cette semaine sauf samedi 9h-13h » : samedi, tu bosses.
            ("(?i)\\b(?:repos|off|pas\\s+de\\s+(?:taf|boulot|travail|shift|service|cr[ée]neau))\\s+(?:pour\\s+)?(?:toute\\s+)?(?:cette|la)\\s+semaine\\s*,?\\s*(?:sauf|[àa]\\s+part|hormis)\\s+(?:le\\s+)?(?=\(weekday)[^\\n]{0,8}?\\s\(hour)\\s?(?:-|–|/|à|a)\\s?\\d)", ""),
            // « Dimanche 6h !!! jusqu'à 11h » : la ponctuation ne sépare pas le début de la fin.
            ("(?i)(\\d{1,2}\\s?(?:h|:)\\s?(?:\\d{2})?)\\s*[!?…]+\\s*(?=(?:jusqu['’]|à\\s+\\d))", "$1 "),
            // « Tu finis à 18h vendredi, pas 21h » : l'heure écartée s'en va.
            ("(?i)(\\bà\\s+\\d{1,2}\\s?h(?:\\s?\\d{2})?)([^\\n\\d.;]{0,20}?)\\s*,?\\s*(?:et\\s+)?\\bpas\\s+(?:à\\s+)?\\d{1,2}\\s?h(?:\\s?\\d{2})?(?=\\s*(?:[.,;!?\\n]|$))", "$1$2"),
            // « 1/2h plus tôt » : une demi-heure, pas de 1 h à 2 h.
            ("(?i)(?<![\\d/])1/2\\s?h(?:eures?)?\\b", "30 min"),
            ("(?i)\\s+mais\\s+(?=\(weekday)\\b)", ", "),
            // « Aubin : lundi 9h-13h. Léa : mardi 9h-13h » : une ligne par personne.
            ("((?i:\(weekday))\\b[^\\n]*?)[ \\t]*[.;,|/]?[ \\t]+(?=\\p{Lu}\\p{Ll}+(?:[ \\t]\\p{Lu}\\p{Ll}*\\.?)?[ \\t]*:[ \\t]*(?i:\(weekday))\\b)", "$1\n"),
            // « Lundi repos pour Tom, toi 9h-17h » : le repos est le sien.
            ("((?i:\(weekday)))\\s+(?i:repos|off)\\s+pour\\s+\\p{Lu}\\p{Ll}+\\s*,?\\s*(?:et\\s+)?(?=(?i:toi|tu)\\b)", "$1 "),
            // « Le magasin sera fermé lundi 18 », « samedi on ferme » : ce jour-là, rien.
            ("(?i)[^\\n.,;!?]*\\b(?:est|sera|serons|sommes|reste|restera)\\s+(?:exceptionnellement\\s+)?ferm[ée]e?s?\\s+(?:le\\s+)?(\(weekday)(?:\\s+\\d{1,2}(?![\\d:hH/])(?:\\s+\(month))?)?)(?=\\s*(?:[.,;!?\\n]|$))", "$1 repos"),
            ("(?i)(\(weekday)(?:\\s+\\d{1,2}(?![\\d:hH/]))?)[^\\n\\d.;]{0,20}\\bon\\s+(?:ferme|est\\s+ferm[ée]s?|sera\\s+ferm[ée]s?)(?!\\p{L})(?!\\s+(?:à|a|vers|plus|t[ôo]t|tard|avec|\\d))", "$1 repos"),
            // « Tu commences à 10 et tu finis à 18 » : sans « h ».
            ("(?i)\\b(commences?|d[ée]butes?|embauches?|finis|finit|termines?|d[ée]bauches?)\\s+(à|a|vers)\\s+(\\d{1,2})(?![\\d:/.,]?\\d|\\s?(?:h|:|/|min))", "$1 $2 $3h"),
            // « Ton shift de samedi de 10h à 18h a été annulé » : rien à ajouter.
            ("(?i)(?:\\bde\\s+)?(?<!\\d)\(hour)\\s?(?:-|–|→|/|à|a)\\s?\(hour)(?=[^\\n\\d.,;]{0,25}?(?<!pas )\\b(?:annul[ée]|supprim[ée])e?s?(?!\\p{L}))", " "),
            ("(?im)(?:\\bannulation|^\\W*annul[ée]e?s?)(?!\\p{L})([^\\n\\d.,;]{0,40}\(weekday)(?:\\s+\\d{1,2}(?![\\d:hH]|\\s?[-–])(?:/\\d{1,2}|\\s+\(month))?)?)\\s*:?\\s*(?:de\\s+)?\(hour)\\s?(?:-|–|→|/|à|a)\\s?\(hour)", "annulé$1"),
            // « Toute la semaine prochaine repos », « tu travailles pas la semaine prochaine » : les sept jours de la suivante, pas de celle-ci.
            ("(?im)^(?![^\\n]*\\b\(weekday)s?\\b)[^\\n\\d]{0,30}?\\b(?:toute\\s+)?(?:la\\s+)?semaine\\s+(prochaine|pro|suivante|d['’]apr[èe]s)(?!\\p{L})[^\\n\\d]{0,18}?\\b(?:repos|off|cong[ée]s?|vacances|(?:n['’e]\\s*)?(?:bosses?|travailles?|taffes?|viens|viendras|bosseras|travailleras)\\s+(?:pas|rien)|pas\\s+de\\s+(?:taf|boulot|travail|shift|service))(?!\\p{L})[^\\n\\p{L}\\d]*$", "semaine prochaine du lundi au dimanche repos"),
            ("(?im)^(?![^\\n]*\\b\(weekday)s?\\b)[^\\n\\d]{0,30}?\\b(?:repos|off|cong[ée]s?|vacances|(?:n['’e]\\s*)?(?:bosses?|travailles?|taffes?|viens|viendras|bosseras|travailleras)\\s+(?:pas|rien)|pas\\s+de\\s+(?:taf|boulot|travail|shift|service))\\s+(?:pour\\s+)?(?:toute\\s+)?(?:la\\s+)?semaine\\s+(prochaine|pro|suivante|d['’]apr[èe]s)[^\\n\\p{L}\\d]*$", "semaine prochaine du lundi au dimanche repos"),
            // « Le resto est fermé demain », « fermeture exceptionnelle samedi », « on n'ouvre pas demain ». « Fermeture samedi » seul est un service.
            ("(?i)[^\\n.,;!?\\d]*?(?:(?<!\\p{L})ferm(?:é|É)e?s?(?!\\p{L})|\\b(?:est|sera|magasin|resto|restaurant|bar|boutique)\\s+ferm[ée]e?(?!\\p{L})|\\bfermeture\\s+(?:exceptionnelle|annuelle|du\\s+(?:magasin|resto|restaurant|bar))|\\bouvr(?:e|ira|ons)\\s+pas)\\s*:?\\s*(?:le\\s+)?(?=(?:\(weekday)|demain|du\\s+\\d)(?!\\p{L}))(?![^\\n]*\\d\\s?h)", "repos "),
            ("(?i)\\b(demain|\(weekday)(?:\\s+\\d{1,2}(?![\\d:hH/-]))?)\\s*:?\\s*(?:c['’]est\\s+|on\\s+est\\s+)?ferm(?:é|É)e?s?(?!\\p{L})(?!\\s+(?:à|de)\\b)", "$1 repos"),
            // « Oublie samedi ». « Au lieu de samedi, tu viens dimanche 10h-18h ». « Samedi non, dimanche oui ».
            ("(?i)(?<!['’])\\boublie[zs]?\\s+(?:pour\\s+)?(?:le\\s+|ton\\s+)?(\(weekday)|demain)(?:\\s+(?:de\\s+)?\(hour)\\s?(?:-|–|/|à)\\s?\(hour))?", "repos $1"),
            ("(?i)\\bau\\s+lieu\\s+d[eu]\\s+(?:ton\\s+)?(\(weekday))\\s*,?\\s+(?=[^\\n]*\(weekday))", "repos $1, "),
            ("(?i)\\b(\(weekday)|demain)\\s*:?\\s+non(?=\\s*[,;.]|\\s+(?:mais|et)\\b)", "$1 repos"),
            // « M / », « Mar x » : seul sur sa ligne, un repos. Sans lui, le « M » suivant passerait pour mardi.
            ("(?m)^([ \\t]*(?:[LMJVSD]|(?i:lun|mar|mer|jeu|ven|sam|dim|\(weekday)))[ \\t]*[:.]?)[ \\t]*(?:/|[xX]|✗|✕|∅)[ \\t]*$", "$1 repos"),
            // « Matin repos, après-midi 14h-18h » : la moitié de repos n'enlève pas l'autre.
            ("(?i)\\b(?:matin|apr[eè]s[- ]midi|aprem|soir)\\s*:?\\s*(?:repos|off|libre)\\b[\\s,/;.&-]*(?:et\\s+)?(?=(?:l['’]\\s*)?(?:matin|apr[eè]s[- ]midi|aprem|soir)\\s*:?\\s*(?:de\\s+)?\\d)", " "),
            // « Lundi 9h », puis « à 13h » sur la ligne d'après.
            ("(?i)(\\d\\s?(?:h|:)\\s?\\d{0,2})[ \\t]*\\n[ \\t]*(?=(?:à|jusqu['’]à)\\s+\\d)", "$1 "),
            // « 0900-1700 » : l'heure sans séparateur. « 2026-2030 » reste des années.
            ("(?<![\\d/.:,-])(?!20[2-9]\\d\\s?[-–]\\s?20[2-9]\\d)([01]\\d|2[0-3])([0-5][05])\\s?[-–]\\s?([01]\\d|2[0-3])([0-5][05])(?![\\d/:-])", "$1h$2-$3h$4"),
            // « … avec Tom ? Il prend samedi et toi dimanche 9h-15h » : son jour, puis le tien.
            ("(?i)\\b[ée]chang\\p{L}*\\s+(?:ton|ta|votre|le)\\s+(\(weekday))\\s+avec\\s+\\p{L}+[^\\n\\p{L}\\d]*(?:il|elle)\\s+(?:prend|fait|fera|prendra)\\s+(?:le\\s+|ton\\s+)?\(weekday)(?:\\s+(?:de\\s+)?\(hour)\\s?(?:-|–|/|à|a)\\s?\(hour))?\\s*(?:et|,)+\\s*toi\\s+(?:tu\\s+\\p{L}+\\s+)?", "repos $1, tu viens "),
            // « Elle fait ton vendredi », « Tom prend ton samedi 10h-18h » : c'est le sien maintenant.
            ("(?i)\\b(?:\\p{L}+)\\s+(?:fait|prend|fera|prendra|r[ée]cup[èe]re)\\s+(?:ton|ta|votre)\\s+(?:(?:shift|cr[ée]neau|service|journ[ée]e|soir[ée]e)\\s+d[eu]\\s+)?(\(weekday))(?:\\s+(?:de\\s+)?\(hour)\\s?(?:-|–|/|à)\\s?\(hour))?(?<!\\s)(?!\\s+(?:\\d|de\\s+\\d))", "repos $1"),
            ("(?<=[h\\d])\\s?(?:\\.{2,}|…)\\s?(?=\\d)", "-"),
            // « Je te donne ton samedi » : cadeau, pas un créneau.
            ("(?i)\\b(?:(?:je|on)\\s+(?:te|vous)\\s+(?:donne|offre|laisse|rends?)|tu\\s+as)\\s+(?:ton|ta|votre)\\s+(?:journ[ée]e\\s+(?:de\\s+)?)?(\(weekday))(?!\\s+(?:\\d|de\\s+\\d|:|matin|soir|aprem))", "repos $1"),
            // « Pas la peine de venir samedi avant 11h » : tu viens, plus tard.
            ("(?i)\\b(?:(?:pas\\s+la\\s+peine|pas\\s+besoin|inutile|pas\\s+oblig[ée]e?)\\s+(?:de\\s+|d['’]\\s*)?(?:venir|toi|arriver|passer)|(?:viens|arrives?)\\s+pas)\\b([^\\n\\d.;,]{0,25}?)\\s*\\bavant\\s+(?=\\d{1,2}\\s?h|midi)", "$1 tu commences à "),
            // « Tom bosse samedi, tu fais dimanche 9h-15h », « Tom fait samedi 9h-15h et toi 15h-19h » : seules les tiennes restent.
            ("(?m)^(?!(?i:tu|on|je|il|elle|qui|toi)\\s)(?:\\p{Lu}\\p{Ll}+)\\s+(?i:fait|bosse|travaille|prend|fera|prendra|vient|est\\s+l[àa])\\s+(?:(?i:le)\\s+)?((?i:\(weekday))(?:\\s+\\d{1,2}(?![\\d:hH/-]))?)(?:\\s+(?:de\\s+)?\(hour)\\s?(?:-|–|/|à)\\s?\(hour))?\\s*(?:,|(?i:et|mais))+\\s*(?=(?i:tu|toi)\\b(?!\\s+(?i:aussi))[^\\n]*(?i:\(weekday)))", ""),
            ("(?m)^(?!(?i:tu|on|je|il|elle|qui|toi)\\s)(?:\\p{Lu}\\p{Ll}+)\\s+(?i:fait|bosse|travaille|prend|fera|prendra|vient|est\\s+l[àa])\\s+(?:(?i:le)\\s+)?((?i:\(weekday))(?:\\s+\\d{1,2}(?![\\d:hH/-]))?)\\s+(?:de\\s+)?\(hour)\\s?(?:-|–|/|à)\\s?\(hour)\\s*(?:,|(?i:et|mais))+\\s*(?=(?i:tu|toi)\\b(?!\\s+(?i:aussi)))", "$1 "),
            // « Tom fait samedi 9h-15h » : ses heures.
            ("(?m)^(?!(?i:tu|on|je|il|elle|qui|toi)\\s)(\\p{Lu}\\p{Ll}+)\\s+(?i:fait|bosse|travaille|prend|fera|prendra)\\s+(?=(?i:le\\s+)?(?i:\(weekday))(?:\\s+\\d{1,2})?\\s+(?:de\\s+)?\(hour)\\s?(?:-|–|/|à)\\s?\(hour)\\W*$)", "$1 : "),
            ("(?im)^\\W*ann[ée]e\\s+(?:scolaire\\s+)?20\\d\\d\\s?[-/–]\\s?(?:20)?\\d\\d\\s*[:,]?", ""),
            // « En plus de samedi, tu peux faire dimanche 10h-14h ? » : le samedi ne change pas.
            ("(?i)\\ben\\s+plus\\s+(?:de\\s+|du\\s+)(?:ton\\s+)?\(weekday)(?:\\s+\\d{1,2}(?![\\d:hH/-]))?\\s*,?\\s+(?=[^\\n]*\(weekday))", ""),
            // « Ouverture 9h lundi, fermeture 21h mardi » : deux jours, pas une journée de douze heures.
            ("(?i)\\b(ouverture[^\\n,]*\\b\(weekday))\\s*,\\s*(?=fermeture[^\\n,]*\\b\(weekday))", "$1\n"),
            // « Prends ton samedi », « Tom te remplace samedi » : tu ne viens pas.
            ("(?i)\\b(?:prends|prend|pose)\\s+(?:ton|ta|votre)\\s+(\(weekday)|(?:journ[ée]e|soir[ée]e)\\s+(?:de\\s+|du\\s+)?\(weekday))(?!\\s+(?:\\d|de\\s+\\d))", "repos $1"),
            ("(?i)\\b(?:\\p{L}+|on)\\s+(?:te|vous)\\s+remplace(?:ra|ront|nt)?\\s+(?:le\\s+)?(\(weekday)|demain)(?:\\s+(?:de\\s+)?\(hour)\\s?(?:-|–|/|à)\\s?\(hour))?(?<!\\s)(?!\\s+(?:\\d|de\\s+\\d))", "repos $1"),
            // « Demain c'est Tom qui bosse à ta place », « Tom fait ton service samedi » : pareil.
            ("(?m)^(?![^\\n]*\\?)(?i:finalement\\s+|du\\s+coup\\s+|alors\\s+)?((?i:\(weekday)|demain|aujourd['’]hui))\\s*,?\\s+(?i:c['’]est\\s+)?(?!(?i:tu|je|j|qui|personne|si|on)\\b)\\p{L}{2,}\\s+(?i:qui\\s+)?(?i:(?:te|vous)\\s+remplace(?:ra)?|(?:bosse(?:ra)?|vient|viendra|travaille(?:ra)?|sera\\s+l[àa])\\s+[àa]\\s+(?:ta|votre)\\s+place|(?:fait|fera|prend|prendra)\\s+(?:ton|ta|votre)\\s+(?:shift|service|cr[ée]neau|place|poste|tour))(?=\\W*$|\\s*,\\s*(?i:toi|tu)\\b)", "repos $1"),
            ("(?m)^(?![^\\n]*\\?)(?i:finalement\\s+|du\\s+coup\\s+|alors\\s+)?(?i:c['’]est\\s+)?(?!(?i:tu|je|j|qui|personne|si|on)\\b)\\p{L}{2,}\\s+(?i:qui\\s+)?(?i:(?:te|vous)\\s+remplace(?:ra)?|(?:bosse(?:ra)?|vient|viendra|travaille(?:ra)?|sera\\s+l[àa])\\s+[àa]\\s+(?:ta|votre)\\s+place|(?:fait|fera|prend|prendra)\\s+(?:ton|ta|votre)\\s+(?:shift|service|cr[ée]neau|place|poste|tour))\\s+((?i:\(weekday)|demain|aujourd['’]hui))(?=\\W*$|\\s*,\\s*(?i:toi|tu)\\b)", "repos $1"),
            // « Repos dimanche et tu viens lundi 9h-17h » : des heures, donc pas un repos.
            ("(?i)\\b(repos|off|cong[ée]|(?:viens|viendras|bosses|travailles|taffes)\\s+pas|pas\\s+(?:de\\s+taf|besoin\\s+de\\s+toi))\\s+((?:le\\s+)?\(weekday)(?:\\s*,\\s*\(weekday))*)\\s+et\\s+(?:toi\\s*,?\\s+)?(?:(?:tu\\s+\\p{L}+|viens)\\s+)?(\(weekday)(?:\\s+\\d{1,2}(?![\\d:hH/-]))?)\\s*:?\\s+(?=(?:de\\s+)?\\d{1,2}\\s?(?:h|:|-))", "$1 $2, tu viens $3 "),
            // « Du 18 au 23 : 14h-21h, repos jeudi », « (repos le 21) » : ce jour-là sort du lot.
            ("(?im)^(?=[^\\n]*\\b(?:repos|off)\\b)(?![^\\n]*\\bau\\s+vendredi\\b[^\\n]*\\b(?:samedi|dimanche)\\b)([^\\n]*\\bau\\s+(?:\(weekday)(?:\\s+\\d{1,2})?|\\d{1,2}(?:/\\d{1,2}|\\s+\\p{L}{3,9})?)\\b[^\\n]*\\d\\s?h?\\s?(?:\\d{2})?)\\s*[,(;.]\\s*(?:avec\\s+|et\\s+|mais\\s+)?(?:repos|off)\\s+(?:l[ea]s?\\s+)?(\(weekday)[^\\n)]{0,30}?)\\)?\\s*$", "$1 sauf $2"),
            ("(?im)^(?=[^\\n]*\\b(?:repos|off)\\b)([^\\n]*\\bau\\s+(?:\(weekday)(?:\\s+\\d{1,2})?|\\d{1,2}(?:/\\d{1,2}|\\s+\\p{L}{3,9})?)\\b[^\\n]*\\d\\s?h?\\s?(?:\\d{2})?)\\s*[,(;.]\\s*(?:avec\\s+|et\\s+|mais\\s+)?(?:repos|off)\\s+(?:l[ea]s?\\s+)?(\\d{1,2}\\b[^\\n)]{0,20}?)\\)?\\s*$", "$1 sauf le $2"),
            ("(?im)^(?=[^\\n]*\\b(?:repos|off)\\b)(?![^\\n]*\\bau\\s+vendredi\\b[^\\n]*\\b(?:samedi|dimanche)\\b)([^\\n]*\\bau\\s+(?:\(weekday)(?:\\s+\\d{1,2})?|\\d{1,2}(?:/\\d{1,2}|\\s+\\p{L}{3,9})?)\\b[^\\n]*\\d\\s?h?\\s?(?:\\d{2})?)\\s*[,(;.]\\s*(?:le\\s+)?(\(weekday)(?:\\s+(?:et\\s+)?\(weekday))*(?:\\s+\\d{1,2})?)\\s+(?:repos|off)\\)?\\s*$", "$1 sauf $2"),
            // « En repos mercredi et jeudi, sinon 10h-18h » : tous les jours sauf ceux-là.
            ("(?im)^[^\\n\\d]{0,20}?\\b(?:repos|off)\\s+(\(weekday)(?:\\s*(?:,|et)\\s*\(weekday))*)\\s*,?\\s*(?:et\\s+)?sinon\\s+([^\\n]+)$", "$2 sauf $1"),
            ("(?i)(?<!\\d)(\(hour)\\s?(?:-|–|/|à|a)\\s?\(hour))\\s+toute\\s+la\\s+semaine(\\s+(?:prochaine|pro|suivante))?\\b", "semaine$2 du lundi au vendredi $1"),
            ("(?i)\\b(?:tu\\s+)?(?:peux\\s+)?te\\s+repose[sr]?\\b", "repos"),
            // « On garde vendredi mais on enlève samedi ».
            ("(?i)\\b(?:on|je|tu)\\s+gardes?\\s+(?:l[ea]\\s+|t(?:on|a)\\s+)?\(weekday)\\b(?!\\s+(?:de\\s+)?\\d)\\s*(?:,|mais|et)?", " "),
            ("(?i)\\b(?:on|je)\\s+(?:t['’e]\\s*)?(?:enl[èe]ve|retire|supprime|vire)\\s+(?:l[ea]\\s+|t(?:on|a)\\s+)?(?:(?:service|shift|cr[ée]neau|journ[ée]e)\\s+d[eu]\\s+)?(\(weekday))\\b(?!\\s+(?:de\\s+)?\\d)", "$1 annulé"),
            // « Tu échanges ton samedi avec Tom ? Il prend 10h-18h et toi dimanche 9h-15h » : ses heures à lui ne sont pas les tiennes.
            ("(?i)\\b[ée]chang\\p{L}*\\s+(?:ton|ta|votre)\\s+(\(weekday))\\s+avec\\s+\\p{L}+[^\\n\\p{L}\\d]*(?:il|elle)\\s+(?:prend|fait|fera|prendra)\\s+(?:de\\s+)?\(hour)\\s?(?:-|–|/|à|a)\\s?\(hour)(?:\\s*(?:et|,)\\s*toi\\b)?", "repos $1, tu viens "),
            // « Ton congé du 22 est refusé », « pas possible pour ton congé vendredi » : tu viens, rien ne bouge.
            ("(?i)\\b(?:ton|ta|le)\\s+(?:cong[ée]|absence|rtt|jour)\\s+(?:du\\s+|de\\s+|le\\s+)?((?:\(weekday)\\s+)?\\d{1,2}|\(weekday))[^\\n.,;!?\\d]{0,20}?\\brefus[ée]e?s?\\s*[,.;]?\\s*(?=(?:donc\\s+|et\\s+)?(?:tu\\s+\\p{L}+\\s+)?(?:de\\s+)?\(hour)\\s?(?:-|–|à|a)\\s?\(hour))", "le $1 "),
            ("(?i)(?:\\b(?:ton|ta|tes|votre|vos|la|les?)\\s+|(?<![^\\n.,;!?])\\s*(?:(?:\(weekday)\\s*|le\\s+)?(?:\\d{1,2}\\s*)?:?\\s*)?)(?:cong[ée]s?|absence|rtt|cp|vacances|jours?|demande\\s+de\\s+\\p{L}+)\\b[^\\n.,;!?]{0,40}?\\b(?:(?:est|sont|a\\s+[ée]t[ée]|ont\\s+[ée]t[ée])\\s+refus[ée]\\p{L}*|refus[ée]e?s?|pas\\s+(?:possible|accept[ée]\\p{L}*|valid[ée]\\p{L}*|accord[ée]\\p{L}*)|impossible)(?!\\p{L})[^\\n.,;!?]*", ""),
            ("(?i)[^\\n.;!?]*\\b(?:pas\\s+possible|impossible|je\\s+(?:ne\\s+)?peux\\s+pas|on\\s+(?:ne\\s+)?peut\\s+pas|je\\s+(?:dois\\s+)?refuser?)\\s+(?:pour|d['’]accepter|d['’]accorder|de\\s+(?:t['’]accorder|te\\s+donner|valider)|accepter|t['’]accorder|te\\s+donner|valider)?\\s*(?:ton|ta|tes|le|la)\\s+(?:cong[ée]s?|absence|repos|rtt|cp|vacances|jours?)\\b[^\\n.,;!?]*", ""),
            // « Mercredi rien », « le 20 rien ».
            // « Formation le 20/01 de 9h à 17h » : des heures payées, pas un jour sans taf. Sans heure, c'est le CFA.
            ("(?im)(^|[.,;!?]\\s*)formation(?=[^\\n.,;]{0,40}?\\b\(hour)\\s?(?:-|–|à|a)\\s?\\d{1,2}\\s?(?:h|:))", "$1"),
            ("(?i)(\(weekday)(?:\\s+\\d{1,2}(?:[/.]\\d{1,2}(?:[/.]\\d{2,4})?|\\s+[a-zéû]{3,9}\\.?)?)?\\s*:?)\\s*formation(?=\\s*(?:de\\s+)?\(hour)\\s?(?:-|–|à|a)\\s?\\d{1,2}\\s?(?:h|:))", "$1"),
            // « 9h-17h du lundi au vendredi, semaine 4 » : la semaine passe devant.
            ("(?im)^(?![^\\n]*semaine[^\\n]*semaine)([^\\n]*\\d[^\\n]*?[^\\s,(])[\\s,(]+(?:(?:pour|en)\\s+)?(?:la\\s+)?(semaine\\s+(?:n°\\s?)?\\d{1,2})\\)?[ .!]*$", "$2 : $1"),
            // « Absence validée le 22 », « j'ai enlevé ton samedi ».
            ("(?i)\\babsence\\s+(?:(?:bien\\s+)?(?:valid|accept|accord|confirm)[ée]+e?\\s+)?(?=(?:le|du|pour|\(weekday))\\b)", "repos "),
            ("(?i)\\b(?:j['’]ai|on\\s+a|je\\s+t['’]ai|on\\s+t['’]a|je\\s+t['’]|on\\s+t['’])\\s*(?:enlev[ée]e?|enl[èe]ve|retir[ée]e?|supprim[ée]e?)\\s+(?:du\\s+|de\\s+|le\\s+)?(?:(?:ton|ta)\\s+)?(?:(?:cr[ée]neau|shift|service|journ[ée]e|taf)\\s+(?:de\\s+|du\\s+)?)?(\(weekday))(?:\\s+(?:de\\s+)?\(hour)\\s?(?:-|–|à|a)\\s?\(hour))?(?<!\\s)", "repos $1"),
            // « Vendredi : fin à 19h ».
            ("(?im)(\(weekday)(?:\\s+\\d{1,2})?)\\s*:?\\s*fin\\s+(à|a|vers)\\s+(?=\\d{1,2}\\s?(?:h|:)\\s?(?:\\d{2})?\\s*(?:[.,;!?]|$))", "$1 tu finis $2 "),
            ("(?i)(\(weekday)(?:\\s+\\d{1,2})?|\\ble\\s+\\d{1,2})\\s*:?\\s*rien(?=\\s*(?:[.,;!?\\n]|et\\b|$))", "$1 repos"),
            // « Dès lundi 18, 7h30-15h30 jusqu'à vendredi ».
            ("(?im)^[^\\n\\d]{0,20}?(?:\\bd[èe]s|\\b[àa]\\s+partir\\s+d[eu])\\s+(?:le\\s+)?(\(weekday)(?:\\s+\\d{1,2})?)\\s*,?\\s*([^\\n]*?\\d[^\\n]*?)\\s+jusqu['’](?:à|a|au)\\s+(\(weekday)(?:\\s+\\d{1,2})?)\\W*$", "du $1 au $3 $2"),
            // « 11h-23h (coupure 15h-18h) » : deux services.
            ("(?i)(?<![\\d/:h])(\(hour))\\s?(?:-|–|→|/|à|a)\\s?(\(hour))\\s*[(,]?\\s*(?:avec\\s+)?(?:une?\\s+)?(?:coupure|coup[ée])\\s*:?\\s*(?:de\\s+)?(\(hour))\\s?(?:-|–|→|/|à|a)\\s?(\(hour))(?!\\s?(?:min|mn|\\d))\\s*\\)?", "$1-$3 et $4-$2 "),
            // « 18/1 9-13 19/1 9-13 » : sans « h », une date par ligne aussi.
            ("(?<=\\d[-–]\\d|\\d[-–]\\d\\d)(?:[ \\t]*[;,|])?[ \\t]+(?=\\d{1,2}/(?:0?[1-9]|1[0-2])[ \\t]*:?[ \\t]*\\d{1,2}[-–]\\d)", "\n"),
            // « Samedi (8h30) jusqu'à 14h ».
            ("(?i)\\(\\s*\(time)\\s*\\)\\s*,?\\s*jusqu['’](?:à|a|au)\\s+\(time)", "$1-$2"),
            // « 19/01 9h00 17h00 20/01 9h00 17h00 » : une date, une ligne.
            ("(?i)(?<=\\dh|\\dh\\d\\d|:\\d\\d|repos|off)(?:[ \\t]*[;,|])?[ \\t]+(?=\\d{1,2}/(?:0?[1-9]|1[0-2])(?:/\\d{2,4})?[ \\t]*:?[ \\t]*(?:\\d{1,2}\\s?(?:h|:)|repos\\b|off\\b))", "\n"),
            // « Logistock, 12 rue des Lilas » : une adresse ne dit pas d'heure.
            ("(?i),?\\s*\\b\\d{1,4}\\s*(?:bis|ter)?,?\\s+(?:rue|avenue|av\\.|boulevard|bd|place|chemin|all[ée]e|impasse|route|quai)\\s[^\\n,.;]*", " "),
            // « SEMAINE 3 (18/01 - 24/01) » est un titre.
            ("(?im)^(?:[^\\p{L}\\d\\n]*)sem(?:aine)?\\.?\\s*(?:n°\\s*)?\\d{1,2}\\s*[(:]?\\s*(?:du\\s+)?(\\d{1,2}/\\d{1,2}(?:/\\d{2,4})?)\\s*(?:-|–|—|au|→)\\s*(\\d{1,2}/\\d{1,2}(?:/\\d{2,4})?)\\s*\\)?\\s*$", "semaine du $1 au $2"),
            // « Mon dimanche » : « mon » n'est pas le lundi anglais.
            // « Nuit de samedi à dimanche » : une seule, celle qui commence samedi.
            ("(?i)\\bnuits?\\s+d[eu]\\s+(\(weekday))\\s+(?:à|a|au)\\s+\(weekday)\\b", "nuit $1"),
            // « Toute la semaine prochaine 9h 17h » : du lundi au vendredi, pas les jours qui restent.
            ("(?i)\\b(?:toute\\s+)?la\\s+semaine\\s+(?:prochaine|pro|suivante)(?=\\s*[:(]?\\s*(?:de\\s+)?\\d{1,2}\\s?(?:h|:))", "semaine prochaine du lundi au vendredi"),
            ("(?i)\\btoute\\s+la\\s+semaine(?=\\s*:?\\s*(?:de\\s+)?\\d{1,2}\\s?(?:h|:))", "du lundi au vendredi"),
            ("(?i)\\b(?:mais\\s+pas|hormis|[àa]\\s+part|sans)\\s+(?:l[ea]s?\\s+)?(?=\(weekday)\\b)", "sauf "),
            ("(?i)\\bmon\\s+(?!(?:tue|wed|thu|fri|sat|sun|to)\\b)(?=[a-zéèàç]{2,})", ""),
            // « 17h/21h et pas 18h/22h » : la plage refusée n'est pas un créneau.
            ("(?i)[\\s,(]*\\b(?:et\\s+)?(?:pas|non(?:\\s+pas)?|au\\s+lieu\\s+de|plut[oô]t\\s+que)\\s+(?:de\\s+)?\(hour)\\s?(?:-|–|/|à|a)\\s?\\d{1,2}\\s?(?:h|:)\\s?(?:\\d{2})?", " "),
            ("(?i)(\\d{1,2})\\s?(?:heures?|h)\\s+et\\s+demie?\\b", "$1h30"),
            ("(?i)(\\d{1,2})\\s?(?:heures?|h)\\s+et\\s+quart\\b", "$1h15"),
            ("(?<![\\d./])(\\d{1,2})\\.\(minutes)(\\s*(?:-|–|—|/|à|a)\\s*)(\\d{1,2})\\.\(minutes)(?![\\d./])", "$1h$2$3$4h$5"),
            ("(?i)\\b(?:we|week[- ]?end)\\s+(?:du|des)\\s+(\\d{1,2})\\s*(?:-|/|&|au|et)\\s*\\d{1,2}\\s+\(month)", "semaine du $1 $2"),
            ("(?i)(?<![\\dh:/])(\\d{1,2})\\s*-\\s*(\\d{1,2})\\s+\(month)", "du $1 au $2 $3"),
            // « Tu viens à 14h au lieu de 16h demain, tu finis à 20h » : l'ancienne heure s'en va.
            ("(?i)(\(first)[^\\n\\d]{0,30}?\(time))\\s+(?:au\\s+lieu\\s+de|et\\s+pas|plut[oô]t\\s+que)\\s+\\d{1,2}\\s?h\\s?(?:\\d{2})?(?=[^\\n\\d]{0,40}?\(last)[^\\n\\d]{0,20}?\(time))", "$1"),
            // « Samedi à 9h ? Tu fais jusqu'à 17h ».
            // « Demain 7h pile, on finit vers 15h ».
            ("(?i)(\\b(?:\(weekday)(?:\\s+\\d{1,2}(?![\\d:hH/-]))?|demain|aujourd'hui)[^\\n\\d]{0,12}?)\(time)((?:(?!\(day))[^\\n\\d]){1,25}?)\(last)(?:(?!\(day))[^\\n\\d]){0,20}?\(time)", "$1$2-$4$3"),
            // « Tu commences samedi à 8h et tu pars à 14h » : le seul jour de la ligne, entre le mot et son heure.
            ("(?im)^((?:(?!\(day))[^\\n\\d])*?)\(first)((?:(?!\(day))[^\\n\\d]){0,20}?)(\(day)\\p{L}*)((?:(?!\(day))[^\\n\\d]){0,12}?)\(time)((?:(?!\(day))[^\\n\\d]){0,30}?)\(last)(?:(?!\(day))[^\\n\\d]){0,20}?\(time)", "$1 $2 $3 $5-$7"),
            // « RDV à 9h samedi, jusqu'à 14h » : le seul jour de la ligne.
            ("(?im)^((?:(?!\(day))[^\\n\\d])*?)\\bà\\s+\(time)([^\\n\\d]{1,40}?)\\bjusqu['’](?:à|a|au)\\s+\(time)", "$1 $3 $2-$4"),
            // « 9h30 pile demain, jusqu'à 18h30 ».
            ("(?im)^(\\W*)\(time)([^\\n\\d]{1,40}?)\\bjusqu['’](?:à|a|au)\\s+\(time)", "$1 $3 $2-$4"),
            ("(?i)\\bà\\s+\(time)((?:(?!\(day))[^\\n\\d]){1,30}?)\\bjusqu['’](?:à|a|au)\\s+\(time)", "$1-$3 $2"),
            // « Mardi même horaire » : idem.
            ("(?i)(\(weekday)(?:\\s+\\d{1,2}(?![\\d:hH])(?:/\\d{1,2}|\\s+\(month))?)?)\\s*:?\\s*(?:aux\\s+|les\\s+)?m[eê]mes?\\s+(?:horaires?|heures?)\\b(?!\\s+que)", "$1 idem"),
            // « 9-13/14-18 » : deux plages, pas le 13/14.
            ("(?<![\\d/:h-])(\\d{1,2}-\\d{1,2})/(?=\\d{1,2}-\\d{1,2}(?![\\d/]))", "$1 et "),
            // Un jour entre les deux heures ne compte que s'il est le seul de la ligne.
            ("(?im)^((?:(?!\(day))[^\\n\\d])*?)\(first)((?:(?!\(day))[^\\n\\d]){0,30}?)\(time)([^\\n\\d]{0,40}?)\(last)[^\\n\\d]{0,20}?\(time)", "$1 $2 $4 $3-$5"),
            ("(?i)\(first)([^\\n\\d]{0,30}?)\(time)((?:(?!\(day))[^\\n\\d]){0,30}?)\(last)(?:(?!\(day))[^\\n\\d]){0,20}?\(time)", "$1 $3 $2-$4")
        ]
    }()

    private static func rangesInWords(_ raw: String) -> String {
        return wordRegexes.reduce(lettersInLine(raw)) { (text: String, rule: (regex: NSRegularExpression, template: String)) -> String in
            rule.regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: rule.template)
        }
    }

    /// Préparées une fois : le texte se relit à chaque frappe.
    private static let wordRegexes: [(regex: NSRegularExpression, template: String)] = wordRules.compactMap { (rule: (pattern: String, template: String)) -> (regex: NSRegularExpression, template: String)? in
        (try? NSRegularExpression(pattern: rule.pattern)).map { (regex: $0, template: rule.template) }
    }

    private static let letterDay: NSRegularExpression? = try? NSRegularExpression(
        // « S2 : » est la semaine 2, pas un samedi. « M - » est un repos.
        pattern: "(?<![\\p{L}\\d'’])(?!S\\d{1,2}\\s*:?\\s+\\p{L})(Lu|Ma|Me|Je|Ve|Sa|Di|LU|MA|ME|JE|VE|SA|DI|lu|ma|me|je|ve|sa|di|[LMJVSD])\\s*:?\\s*(?:(?=(?:\\d{1,2}(?:/\\d{1,2})?\\s+)?(?:\\d{1,2}\\s?(?:h|:|-)|(?i:repos|off|rh|cp|cong[ée]s?)\\b))|([-–—xX](?=\\s*(?:[/,;|]|$))|(?<!\\p{L}\\p{L})R(?=\\s|[/,;|]|$)))")

    /// « L 9h-12h M 9h-12h M repos J 14h-18h » sur une seule ligne : chaque lettre devient son jour. Une lettre par ligne est déjà lue.
    private static func lettersInLine(_ raw: String) -> String {
        guard let regex = letterDay else { return raw }
        return raw.components(separatedBy: "\n").map { (line: String) -> String in
            let found: [NSTextCheckingResult] = regex.matches(in: line, range: NSRange(line.startIndex..., in: line))
            // Deux lettres suffisent si la ligne ouvre dessus : « S 9h-18h D 9h-13h ».
            let isShort: Bool = found.allSatisfy { $0.range(at: 1).length == 2 }
            if found.count < (found.first?.range.location == 0 || isShort ? 2 : 3) { return line }
            var result: String = ""
            var from: String.Index = line.startIndex
            var last: Int = -1
            for match in found {
                guard let range = Range(match.range(at: 1), in: line) else { return line }
                let index: Int = line[range] == "M" ? (last == 1 ? 2 : 1) : (["L": 0, "Lu": 0, "Ma": 1, "Me": 2, "J": 3, "Je": 3, "V": 4, "Ve": 4, "S": 5, "Sa": 5, "D": 6, "Di": 6][line[range].capitalized] ?? 0)
                // Les jours doivent se suivre, sinon ces lettres veulent dire autre chose.
                if index <= last { return line }
                result += line[from..<range.lowerBound] + letterNames[index]
                from = range.upperBound
                if let dash = Range(match.range(at: 2), in: line) {
                    result += " repos"
                    from = dash.upperBound
                }
                last = index
            }
            return result + line[from...]
        }.joined(separator: "\n")
    }

    private static let letterNames: [String] = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]

    /// « 18-19-21 janvier », « les 18/19/21 9h-17h » : trois jours, pas une date. « 18-01-2027 » en est une.
    private static func dayLists(_ text: String) -> String {
        let month: String = "(?:janv|f[ée]vr|mars|avr|mai|juin|juil|ao[uû]t|sept|oct|nov|d[ée]c)"
        let rules: [(String, String)] = [
            ("(?i)(?<![\\d/.:h-])(\\d{1,2})([-/])(\\d{1,2})\\2(\\d{1,2})\\2(\\d{1,2})(?=\\s+\(month))", "$1, $3, $4, $5"),
            ("(?i)(?<![\\d/.:h-])(\\d{1,2})([-/])(\\d{1,2})\\2(\\d{1,2})(?=\\s+\(month))", "$1, $3, $4"),
            ("(?i)\\bles\\s+(\\d{1,2})([-/])(\\d{1,2})\\2(\\d{1,2})\\s*:?\\s+(?=(?:de\\s+)?\\d{1,2}\\s?h)", "les $1, $3 et $4 : "),
            // « Les samedis 16, 23 et 30 » : ceux-là, pas tous les samedis.
            ("(?i)\\bles\\s+(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)s\\s+(?=\\d{1,2}\\s*(?:,|et\\b)\\s*\\d{1,2})", "les "),
            // « Les 18, 19 et 21 9h-17h » : le dernier jour ne se colle pas à l'heure.
            ("(?i)\\b(les?\\s+\\d{1,2}(?:\\s*(?:,|et|&)\\s*\\d{1,2})+)\\s+(?=(?:de\\s+)?\\d{1,2}\\s?(?:h|-|–))", "$1 : "),
            ("(?<![\\d/-])(\\d{1,2}/\\d{1,2})\\s?-\\s?(\\d{1,2}/\\d{1,2})\\s?-\\s?(\\d{1,2}/\\d{1,2})(?![\\d/])", "$1, $2, $3"),
            ("(?i)(week-?end[^\\n]{0,30}\\d\\s?h?)\\s*,?\\s*les\\s+(?:deux|2)\\s+jours\\b", "$1"),
            ("(?<![\\d/.:h-])(\\d{1,2})-(0[1-9]|1[0-2])-(20\\d{2})(?!\\d)", "$1/$2/$3")
        ]
        // « Le week-end du 16 » : samedi et dimanche.
        var text: String = text
        while let found = DonneesText.matches("(?i)\\b(?:le |ce )?week[- ]?end du (\\d{1,2})(?= |$)(?! ?(?:au|/))", in: text).first, let first = Int(found[1]), (1...27).contains(first) {
            text = text.replacingOccurrences(of: found[0], with: "les \(first) et \(first + 1)")
        }
        return rules.reduce(text) { (line: String, rule: (String, String)) -> String in line.replacingOccurrences(of: rule.0, with: rule.1, options: .regularExpression) }
    }

    static func read(_ raw: String, week: Date, calendar: Calendar, now: Date = Date(), guessesWeek: Bool = false,
                     names: [String] = [], known: [DateInterval] = []) -> Result {
        let raw: String = PlanningLines.inEight(PlanningLines.datedLetters(PlanningChatLog.recent(dayLists(SpokenNumbers.digits(raw)), calendar: calendar), now: now, calendar: calendar), now: now, calendar: calendar)
        if let move = PlanningDayMove.find(raw, known: known, now: now, calendar: calendar) {
            var output: Result = move.rest.contains(where: { $0.isLetter }) ? read(move.rest, week: week, calendar: calendar, now: now, guessesWeek: guessesWeek, names: names, known: known) : Result()
            for one in move.to where !output.entries.contains(where: { $0.day == one.day }) {
                output.entries.append(Entry(id: output.entries.count, day: one.day, ranges: [one.range], isGuessed: move.isGuessed))
            }
            output.cancelled += move.from.filter { !output.cancelled.contains($0) }
            return output
        }
        if let old = PlanningDayMove.replaced(raw, week: week, guessesWeek: guessesWeek, now: now, calendar: calendar) {
            var output: Result = read(old.rest, week: week, calendar: calendar, now: now, guessesWeek: guessesWeek, names: names, known: known)
            // Rien de lu à la place : l'ancien jour reste.
            if !output.entries.isEmpty {
                output.cancelled += old.days.filter { (day: Date) -> Bool in !output.cancelled.contains(day) && !output.entries.contains { $0.day == day } }
            }
            return output
        }
        let closing: ClosingHours.Filled = ClosingHours.filled(raw, known: known, calendar: calendar)
        var habit: ClosingHours.Filled = MomentHours.filled(closing.text, known: known, calendar: calendar)
        habit.starts.formUnion(closing.starts)
        habit.ends.formUnion(closing.ends)
        if !habit.isEmpty {
            var output: Result = read(habit.text, week: week, calendar: calendar, now: now, guessesWeek: guessesWeek, names: names)
            let isGuess: (ShiftTimeRange) -> Bool = { habit.ends.contains($0.endMinutes) || habit.starts.contains($0.startMinutes) }
            output.entries = output.entries.map { (entry: Entry) -> Entry in
                Entry(id: entry.id, day: entry.day, ranges: entry.ranges, isGuessed: entry.isGuessed || entry.ranges.contains(where: isGuess))
            }
            output.isHabit = true
            return output
        }
        let text: String = withoutOldHours(spelled(PlanningLines.datesFirst(PlanningLines.joined(PlanningBySlot.byPerson(PlanningSlotNames.filled(PastedTable.flattened(raw)), names: names)), now: now, calendar: calendar)), known: known, calendar: calendar)
        if let chat = PlanningChatLog.messages(text, calendar: calendar) {
            return conversation(chat, week: week, calendar: calendar, now: now, guessesWeek: guessesWeek, names: names, known: known)
        }
        if let wish = PlanningRepeat.find(text, week: week, guessesWeek: guessesWeek, known: known, now: now, calendar: calendar) {
            return repeated(wish, names: names, known: known, now: now, calendar: calendar)
        }
        if let pairs = PlanningPairs.find(text, now: now, calendar: calendar),
           let output = taken(pairs, names: names, known: known, now: now, calendar: calendar) { return output }
        if let every = PlanningEvery.find(text, now: now, calendar: calendar) {
            var output: Result = read(every.rest, week: week, calendar: calendar, now: now, guessesWeek: guessesWeek, names: names, known: known)
            let all: [(day: Date, ranges: [ShiftTimeRange])] = output.entries.flatMap { (entry: Entry) -> [(day: Date, ranges: [ShiftTimeRange])] in
                every.dates(from: entry.day, now: now, calendar: calendar).map { (day: $0, ranges: entry.ranges) }
            }.sorted { $0.day < $1.day }
            // Sans date de fin, le nombre de semaines est supposé.
            output.entries = all.enumerated().map { Entry(id: $0.offset, day: $0.element.day, ranges: $0.element.ranges, isGuessed: every.until == nil) }
            output.isRepeated = true
            output.isOpenEnded = every.until == nil
            return output
        }
        let lines: [String] = split(text)
        // Une ligne à relire s'affiche comme tu l'as reçue.
        let received: [String] = split(raw)
        let scanned: [[MessageToken]] = lines.map { MessageScanner.tokens($0) }
        let plain: MessageReader = reader(scanned, week: week, calendar: calendar, now: now, guessesWeek: guessesWeek)
        var used: MessageReader = plain
        if guessesWeek, !plain.namesWeek, plain.usesWeekday, isPast(plain, now: now, calendar: calendar) {
            let next: Date = PlanningRules.shiftWeek(plain.base, by: 1, calendar: calendar)
            used = reader(scanned, week: next, calendar: calendar, now: now, guessesWeek: guessesWeek)
            used.isShifted = true
        }
        var output: Result = adjusted(result(used, lines: lines, names: names), lines: lines, known: known, now: now, calendar: calendar)
        if received.count == lines.count {
            let shown: [String: String] = Dictionary(zip(lines, received), uniquingKeysWith: { (a: String, _: String) in a })
            output.skippedLines = output.skippedLines.map { shown[$0] ?? $0 }
        }
        return output
    }

    /// Deux semaines qui se relaient, chacune à ses dates. nil : des dates sont écrites, le message se lit normalement.
    private static func taken(_ pairs: PlanningPairs, names: [String], known: [DateInterval], now: Date, calendar: Calendar) -> Result? {
        var output: Result = Result()
        func entries(flips: Bool) -> [Entry]? {
            output.skippedLines = []
            var all: [Entry] = []
            for part in pairs.parts {
                for (index, monday) in pairs.weeks(part.kind, flips: flips, now: now, calendar: calendar).enumerated() {
                    let one: Result = read(part.text, week: monday, calendar: calendar, now: monday, names: names)
                    let end: Date = PlanningRules.shiftWeek(monday, by: 1, calendar: calendar)
                    if one.entries.contains(where: { $0.day < monday || $0.day >= end }) || !one.people.isEmpty { return nil }
                    if index == 0 { output.skippedLines += one.skippedLines }
                    all += one.entries
                }
            }
            return all
        }
        func matches(_ list: [Entry]) -> Int {
            return list.filter { (entry: Entry) -> Bool in
                known.contains { calendar.isDate($0.start, inSameDayAs: entry.day) && calendar.component(.hour, from: $0.start) * 60 + calendar.component(.minute, from: $0.start) == entry.ranges.first?.startMinutes }
            }.count
        }
        guard var found = entries(flips: false) else { return nil }
        // Tes créneaux déjà notés disent quelle semaine est la A.
        var isKnown: Bool = !pairs.isLettered
        if pairs.isLettered, let other = entries(flips: true), matches(other) != matches(found) {
            isKnown = true
            if matches(other) > matches(found) { found = other }
        }
        let today: Date = calendar.startOfDay(for: now)
        let kept: [Entry] = found.filter { $0.day >= today && (pairs.until == nil || $0.day <= pairs.until ?? $0.day) }.sorted { $0.day < $1.day }
        if kept.isEmpty { return nil }
        output.entries = kept.enumerated().map { Entry(id: $0.offset, day: $0.element.day, ranges: $0.element.ranges, isGuessed: pairs.until == nil || !isKnown) }
        output.isRepeated = true
        output.isOpenEnded = pairs.until == nil && isKnown
        output.isLetterGuessed = !isKnown
        return output
    }

    /// « Samedi 14h-18h au lieu de 13h-17h » : l'ancienne plage n'est pas un deuxième créneau.
    private static func withoutOldHours(_ text: String, known: [DateInterval], calendar: Calendar) -> String {
        let time: String = "\\d{1,2}[ \\t]*(?:h|:)?[ \\t]*(?:[0-5]\\d)?"
        let whole: String = "(?:de[ \\t]+)?\(time)[ \\t]*(?:-|–|/|à|a)[ \\t]*\(time)"
        let verbs: String = "(?:devien\\w*|deviendr\\w*|pass(?:e|ent|era)|remplac\\w*|chang\\w*|d[ée]cal\\w*|d[ée]plac\\w*)"
        var text: String = text
        for old in [
            // « 12,50 €/h » : un tarif, pas une heure.
            "(?<![\\d.,])\\d{1,4}(?:[.,]\\d{1,2})?[ \\t\u{00A0}\u{202F}]*(?:€|euros?\\b|eur\\b)(?:\\d{2})?(?:[ \\t]*(?:/|par[ \\t]|de[ \\t]l['’])[ \\t]*h(?:eure)?\\b)?",
            // « Ton 14h-18h de samedi devient 10h-14h ».
            "\(whole)(?=[^\\d\\n]{0,25}\\b\(verbs)\\b[^\\d\\n]{0,10}\(whole))",
            // « Samedi passe de 14h-18h à 10h-14h ».
            "(?<=\\b(?:passe|passent|change|décale|decale|décalé|decale|déplacé|deplace)\\s)de[ \\t]+\(whole)(?=[ \\t]*[àa][ \\t]+\(whole))",
            // « C'est plus 14h-18h mais 10h-14h ».
            "\\b(?:plus|pas)[ \\t]+\(whole)(?=[ \\t,]*mais[^\\d\\n]{0,15}\(whole))",
            // « Décale demain de 14h à 16h » : l'ancien début, puis le nouveau. Aucun créneau à cette heure-là : c'est la nouvelle plage.
            !startsAtOldHour(text, known: known, calendar: calendar) ? "(?!)" : "(?<=\\b(?:décale|decale|décaler|decaler|décalé|repousse|repoussé|avance|avancé|avancer|repousser)\\b[^\\d\\n]{0,20})\\bde[ \\t]+\(time)(?=[ \\t]*[àa][ \\t]+\(time)(?![ \\t]*[-–àa/][ \\t]*\\d))"
        ] {
            text = text.replacingOccurrences(of: old, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        return text.replacingOccurrences(of: "(?:au lieu d[eu]s?|[àa] la place d[eu]s?|plut[oô]t que|et pas|et plus|et non|, ?pas)[ \\t]+(?:de[ \\t]+)?\(time)[ \\t]*(?:-|–|/|à|a|[ \\t])[ \\t]*\(time)(?![ \\t]*[-–àa/][ \\t]*\\d)",
                                         with: " ", options: [.regularExpression, .caseInsensitive])
    }

    /// « Décale samedi de 14h à 18h » : vrai si un de tes créneaux commence bien à 14 h.
    private static func startsAtOldHour(_ text: String, known: [DateInterval], calendar: Calendar) -> Bool {
        if known.isEmpty { return true }
        guard let found = DonneesText.matches("(?i)(?:décal|decal|repouss|avanc)[^\\d\\n]{0,28}\\bde[ \\t]+(\\d{1,2})[ \\t]*(?:h|:)?[ \\t]*([0-5]\\d)?", in: text).first, found.count > 1,
              let hour = Int(found[1]) else { return true }
        let minute: Int = found.count > 2 ? Int(found[2]) ?? 0 : 0
        return known.contains { (slot: DateInterval) -> Bool in
            let c: DateComponents = calendar.dateComponents([.hour, .minute], from: slot.start)
            return c.hour == hour && c.minute == minute
        }
    }

    private static func split(_ text: String) -> [String] {
        return text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Une ligne sans plage corrige un créneau déjà noté : « tu finis à 17h samedi ».
    private static func adjusted(_ read: Result, lines: [String], known: [DateInterval], now: Date, calendar: Calendar) -> Result {
        // « 30 min plus tard demain » n'a pas d'heure : la ligne n'est pas comptée comme non lue.
        let moves: [String] = lines.filter { !read.skippedLines.contains($0) && PlanningAdjust.isMove($0) }
        if known.isEmpty || (read.skippedLines.isEmpty && moves.isEmpty) { return read }
        var result: Result = read
        result.skippedLines = []
        for line in read.skippedLines + moves {
            guard !ClosingHours.isOpenEnded(line), let found = PlanningAdjust.read(line, known: known, now: now, calendar: calendar),
                  !result.entries.contains(where: { $0.day == found.day }) else {
                if !moves.contains(line) { result.skippedLines.append(line) }
                continue
            }
            result.entries.append(Entry(id: result.entries.count, day: found.day, ranges: [found.range]))
        }
        return result
    }

    /// « Tu peux samedi ? », puis « 9h-17h » : les heures vont au jour demandé juste avant.
    private static func answered(_ chat: [PlanningChatLog.Message]) -> [PlanningChatLog.Message] {
        var asked: (day: String, index: Int)? = nil
        return chat.enumerated().map { (index: Int, message: PlanningChatLog.Message) -> PlanningChatLog.Message in
            let tokens: [MessageToken] = MessageScanner.tokens(spelled(message.text))
            let days: Int = tokens.filter { $0.isDay }.count
            let hasHours: Bool = tokens.contains { $0.isRange || $0.isHour }
            if days == 1, !hasHours, !tokens.contains(.rest) {
                asked = (day: message.text, index: index)
                return message
            }
            guard let found = asked, days == 0, tokens.contains(where: { $0.isRange }), index - found.index <= 4 else {
                if days > 0 { asked = nil }
                return message
            }
            asked = nil
            var whole: PlanningChatLog.Message = message
            whole.text = found.day.replacingOccurrences(of: "[?!.]", with: " ", options: .regularExpression) + " " + message.text
            return whole
        }
    }

    /// Chaque message est lu à sa date. Un message plus récent remplace ce qu'un ancien disait du même jour, sauf « en plus ».
    private static func conversation(_ chat: [PlanningChatLog.Message], week: Date, calendar: Calendar, now: Date, guessesWeek: Bool,
                                     names: [String], known: [DateInterval]) -> Result {
        var ranges: [Date: [ShiftTimeRange]] = [:]
        var guessed: Set<Date> = []
        var result: Result = Result()
        for message in answered(chat) {
            let sent: Date = message.sent.map { min($0, now) } ?? now
            let one: Result = read(message.text, week: guessesWeek ? sent : week, calendar: calendar, now: sent, guessesWeek: guessesWeek, names: names, known: known)
            let adds: Bool = DonneesText.words(message.text).contains("aussi") || DonneesText.fold(message.text).contains("en plus")
            for entry in one.entries {
                let old: [ShiftTimeRange] = adds ? ranges[entry.day] ?? [] : []
                ranges[entry.day] = old + entry.ranges.filter { !old.contains($0) }
                if entry.isGuessed { guessed.insert(entry.day) } else { guessed.remove(entry.day) }
                result.cancelled.removeAll { $0 == entry.day }
            }
            for day in one.cancelled where day >= calendar.startOfDay(for: now) {
                ranges[day] = nil
                if !result.cancelled.contains(day) { result.cancelled.append(day) }
            }
            result.skippedLines += one.skippedLines
            for name in one.people where !result.people.contains(name) { result.people.append(name) }
        }
        // Une vieille conversation : ce qui est passé n'est plus à noter, s'il reste des jours à venir.
        let today: Date = calendar.startOfDay(for: now)
        let days: [Date] = ranges.keys.sorted()
        let kept: [Date] = days.contains { $0 >= today } ? days.filter { $0 >= today } : days
        result.entries = kept.enumerated().map { Entry(id: $0.offset, day: $0.element, ranges: ranges[$0.element] ?? [], isGuessed: guessed.contains($0.element)) }
        if !result.entries.isEmpty { result.people = [] }
        return result
    }

    private static func repeated(_ wish: PlanningRepeat.Wish, names: [String], known: [DateInterval], now: Date, calendar: Calendar) -> Result {
        let written: Result = read(wish.rest, week: wish.target, calendar: calendar, now: now, names: names)
        let changed: [Entry] = written.entries.filter { PlanningRules.weekStart(for: $0.day, calendar: calendar) == wish.target }
        var ranges: [Date: [ShiftTimeRange]] = [:]
        for slot in PlanningRepeat.shifts(wish, known: known, calendar: calendar) {
            let day: Date = calendar.startOfDay(for: slot.start)
            let c: DateComponents = calendar.dateComponents([.hour, .minute], from: slot.start)
            let from: Int = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            let to: Int = from + Int((slot.duration / 60).rounded())
            if to <= from + 1440 { ranges[day, default: []].append(ShiftTimeRange(startMinutes: from, endMinutes: to, crossesMidnight: to > 1440)) }
        }
        let isEmpty: Bool = ranges.isEmpty
        // Les heures écrites remplacent celles du même jour.
        for entry in changed { ranges[entry.day] = entry.ranges }
        var result: Result = Result()
        result.entries = ranges.keys.sorted().enumerated().map { Entry(id: $0.offset, day: $0.element, ranges: ranges[$0.element] ?? []) }
        result.skippedLines = written.skippedLines
        result.week = wish.target
        result.emptySource = isEmpty ? wish.source : nil
        return result
    }

    private static func reader(_ lines: [[MessageToken]], week: Date, calendar: Calendar, now: Date, guessesWeek: Bool) -> MessageReader {
        var reader: MessageReader = MessageReader(monday: PlanningRules.weekStart(for: week, calendar: calendar), now: now, calendar: calendar)
        reader.guessesWeek = guessesWeek
        for (index, tokens) in lines.enumerated() { reader.read(tokens, line: index) }
        return reader
    }

    private static func isPast(_ reader: MessageReader, now: Date, calendar: Calendar) -> Bool {
        let today: Date = calendar.startOfDay(for: now)
        // « 1ère semaine » ne parle pas d'une semaine déjà entamée.
        if reader.countsWeeks { return reader.found.contains { $0.day < today } }
        // « Lundi 8h-12h annulé » : le lundi qui vient, pas celui d'hier.
        if reader.found.isEmpty { return !reader.cancelled.isEmpty && reader.cancelled.allSatisfy { $0 < today } }
        return reader.found.allSatisfy { $0.day < today }
    }

    private static func result(_ reader: MessageReader, lines: [String], names: [String]) -> Result {
        let mine: MessageOwners.Choice = MessageOwners.choose(reader.found, names: names, saysYou: lines.contains { $0.range(of: "(?:^\\W*(?:pour )?toi\\b)|\\btoi *:? +(?:de +|tu +)?\\d", options: [.regularExpression, .caseInsensitive]) != nil })
        var result: Result = Result()
        result.people = mine.people
        let bad: Set<Int> = reader.unreadable
        let kept: [MessageReader.Found] = mine.kept.filter { !bad.contains($0.line) }
        var order: [Date] = []
        var byDay: [Date: [MessageReader.Found]] = [:]
        for item in kept {
            if byDay[item.day] == nil { order.append(item.day) }
            if byDay[item.day, default: []].contains(where: { $0.range == item.range }) { continue }
            // « 14h-18h ou 15h-19h » : une seule des deux, à regarder.
            if let twin = byDay[item.day]?.firstIndex(where: { $0.line == item.line && $0.owners == item.owners && $0.range.startMinutes < item.range.endMinutes && item.range.startMinutes < $0.range.endMinutes }) {
                byDay[item.day]?[twin].isGuessed = true
                byDay[item.day]?[twin].other = item.range
                continue
            }
            byDay[item.day, default: []].append(item)
        }
        for (index, day) in order.enumerated() {
            let items: [MessageReader.Found] = byDay[day] ?? []
            result.entries.append(Entry(id: index, day: day, ranges: items.map { $0.range },
                                        isGuessed: items.contains { $0.isGuessed }, other: items.compactMap { $0.other }.first))
        }
        let useful: Set<Int> = mine.others.union(kept.map { $0.line })
        for (index, line) in lines.enumerated() where bad.contains(index) || (reader.withHours.contains(index) && !useful.contains(index)) {
            result.skippedLines.append(line)
        }
        // Le repos d'un collègue n'est pas le tien.
        // « Tom, lundi 9h-13h, samedi repos » : un seul prénom en tête, on s'adresse à toi.
        let called: Set<String> = Set(reader.found.flatMap { $0.owners } + reader.freed.map { $0.owner })
        let isCalled: Bool = called.count == 1 && result.people.isEmpty && !kept.isEmpty
        let mineFree: [Date] = reader.freed.filter { isCalled || ScheduleTextParser.nameScore(rowName: $0.owner, variants: names) >= 0.6 }.map { $0.day }
        if result.people.isEmpty { result.cancelled = reader.cancelled.union(mineFree).filter { (d: Date) -> Bool in !order.contains(d) }.sorted() }
        if reader.isShifted || reader.namesWeek { result.week = reader.countsWeeks ? reader.base : reader.monday }
        return result
    }
}

/// À qui est chaque créneau.
enum MessageOwners {
    struct Choice {
        var kept: [MessageReader.Found]
        var people: [String]
        /// Lignes des collègues, écartées sans être « à relire ».
        var others: Set<Int> = []
    }

    /// `saysYou` : une ligne « Toi : … » existe, donc le prénom d'une autre ligne n'est pas le tien.
    static func choose(_ found: [MessageReader.Found], names: [String], saysYou: Bool = false) -> Choice {
        var people: [String] = []
        for item in found {
            for owner in item.owners where !people.contains(owner) { people.append(owner) }
        }
        if people.isEmpty { return Choice(kept: found, people: []) }
        let mine: Set<String> = Set(people.filter { ScheduleTextParser.nameScore(rowName: $0, variants: names) >= 0.6 })
        if !mine.isEmpty {
            let kept: [MessageReader.Found] = found.filter { $0.owners.isEmpty || $0.owners.contains { mine.contains($0) } }
            return Choice(kept: kept, people: [], others: Set(found.map { $0.line }))
        }
        // Un seul prénom, en tête : « Tom, lundi 9h-13h ». On s'adresse à toi.
        if people.count == 1, !saysYou, found.allSatisfy({ $0.owners.isEmpty || $0.isHeading }) { return Choice(kept: found, people: []) }
        let yours: [MessageReader.Found] = found.filter { $0.owners.isEmpty }
        if saysYou, !yours.isEmpty { return Choice(kept: yours, people: [], others: Set(found.map { $0.line })) }
        return Choice(kept: yours, people: people)
    }
}

/// Suit le message mot après mot : les jours en attente reçoivent les heures qui suivent.
struct MessageReader {
    struct Found: Equatable {
        let line: Int
        let day: Date
        var range: ShiftTimeRange
        var owners: [String] = []
        /// Prénom donné en tête de ligne ou seul sur sa ligne, et non collé aux heures.
        var isHeading: Bool = false
        var isGuessed: Bool = false
        var other: ShiftTimeRange? = nil
    }

    private(set) var monday: Date
    /// La semaine de départ, d'où se comptent « 1ère » et « 2ème semaine ».
    let base: Date
    private(set) var countsWeeks: Bool = false
    private(set) var found: [Found] = []
    /// Lignes avec une heure impossible ou une date qui ne tombe pas le jour écrit.
    private(set) var unreadable: Set<Int> = []
    private(set) var withHours: Set<Int> = []
    /// Jours dits sans taf, sans prénom de collègue sur la ligne.
    private(set) var cancelled: Set<Date> = []
    /// Les repos écrits sous un prénom : les tiens comptent, pas ceux des autres.
    private(set) var freed: [(day: Date, owner: String)] = []
    private(set) var namesWeek: Bool = false
    private(set) var usesWeekday: Bool = false
    var isShifted: Bool = false

    private let now: Date
    private let calendar: Calendar
    private var days: [Date] = []
    private var isOpen: Bool = false
    private var guessed: Bool = false
    private var heading: String? = nil
    private var lastLetter: Int = -1
    private var lastWritten: Date? = nil
    /// Le dernier jour écrit avait sa date, ou la tenait du jour d'avant : « lundi 18, mardi, mercredi ».
    private var followsDate: Bool = false
    var guessesWeek: Bool = false

    init(monday: Date, now: Date, calendar: Calendar) {
        self.monday = monday
        self.base = monday
        self.now = now
        self.calendar = calendar
    }

    /// « Planning du 16/11 au 22/11 : lundi 9h-12h » sur une seule ligne : le début dit la semaine, pas sept jours de 9 h à 12 h.
    private static func withoutTitle(_ tokens: [MessageToken]) -> [MessageToken] {
        guard let index = tokens.firstIndex(where: { $0 == .to || $0 == .link }), index > 0, index + 1 < tokens.count, !tokens[..<index].contains(.rest),
              case .date(let day, let month, let year) = tokens[index - 1], case .date(_, let last, _) = tokens[index + 1] else { return tokens }
        let after: Int? = tokens[(index + 2)...].firstIndex { $0 != .comma && $0 != .link && $0 != .word }
        guard let next = after, case .weekday = tokens[next] else { return tokens }
        return Array(tokens[..<(index - 1)]) + [.week(day: day, month: month ?? last, year: year)] + Array(tokens[next...])
    }

    mutating func read(_ raw: [MessageToken], line: Int) {
        let tokens: [MessageToken] = Self.withoutTitle(raw)
        var state: LineState = LineState(tokens: tokens)
        if let name = state.headingName {
            heading = name
            if state.isOnlyName { return }
        }
        // « Léa : lundi 9h-17h », puis « Toi : jeudi 12h-20h » : la suite n'est plus à Léa.
        if tokens.first == .second { heading = nil }
        // Un jour sans rien derrière, puis une nouvelle ligne avec son jour : le premier était vide.
        if state.startsWithDay && !isOpen { days = [] }
        if tokens.contains(where: { $0.isRange || $0.isHour }) { withHours.insert(line) }
        while let token = state.next() { apply(token, &state, line) }
        attachBuffered(&state, line)
        if let first = weekTitle(tokens) {
            moveToWeek(day: first.day, month: first.month, year: first.year)
        }
    }

    /// « Planning du 28/12 au 03/01 », sans heure : c'est la semaine des lignes qui suivent.
    private func weekTitle(_ tokens: [MessageToken]) -> (day: Int, month: Int?, year: Int?)? {
        if tokens.contains(where: { $0.isRange || $0.isHour || $0 == .rest }) { return nil }
        guard let index = tokens.firstIndex(of: .to), index > 0, index + 1 < tokens.count,
              case .date(let day, let month, let year) = tokens[index - 1], case .date(_, let last, _) = tokens[index + 1] else { return nil }
        return (day, month ?? last, year)
    }

    private mutating func apply(_ token: MessageToken, _ state: inout LineState, _ line: Int) {
        switch token {
        case .week(let day, let month, let year): moveToWeek(day: day, month: month, year: year)
        case .weekNumber(let number, let year): moveToWeek(number: number, year: year)
        case .weekOffset(let offset):
            monday = PlanningRules.shiftWeek(PlanningRules.weekStart(for: now, calendar: calendar), by: offset, calendar: calendar)
            namesWeek = true
        case .weekOrdinal(let number):
            monday = PlanningRules.shiftWeek(base, by: number - 1, calendar: calendar)
            countsWeeks = true
        case .weekday(let index): add(weekday: index, &state, line)
        case .letter(let letter):
            guard let index = weekday(letter) else { return }
            add(weekday: index, &state, line)
        case .date(let day, let month, let year):
            guard let date = ScheduleTextParser.resolveDay(day: day, month: month, year: year, near: near(month: month), calendar: calendar) else {
                unreadable.insert(line)
                return
            }
            add(date, &state, line)
            followsDate = true
        case .relative(let offset):
            let today: Date = calendar.startOfDay(for: now)
            add(calendar.date(byAdding: .day, value: offset, to: today) ?? today, &state, line)
        case .everyDay:
            for offset in 0..<7 { add(calendar.date(byAdding: .day, value: offset, to: monday) ?? monday, &state, line) }
        case .nextOne: nextOne(state)
        case .rest where !state.waiting.isEmpty:
            // « 9h-17h samedi, dimanche repos » et « 9h-17h samedi, off dimanche » : les heures restent au samedi.
            state.restLeads = state.waiting.count < 2 || state.waitingChunk != state.chunk
            if !state.restLeads, let free = state.waiting.popLast(), state.names.isEmpty, heading == nil { cancelled.insert(free) }
            attachBuffered(&state, line)
        case .rest:
            state.restLeads = days.isEmpty || isOpen
            if !isOpen && state.names.isEmpty {
                if let heading { freed += days.map { (day: $0, owner: heading) } } else { cancelled.formUnion(days) }
            }
            days = []
            isOpen = false
        case .range(let range): attach(range, &state, line)
        case .broken: unreadable.insert(line)
        case .name(let name): state.names.append((name, state.chunk))
        case .to: state.isSpan = state.lastDay != nil && state.previousIsDay
        case .except: state.excludes = true
        case .same:
            // « Dimanche reste pareil 9h-13h » : ses heures sont écrites.
            guard let last = found.last?.day, !isOpen, !state.hoursFollow else { return }
            for item in found.filter({ $0.day == last }) { attach(item.range, &state, line) }
            state.copied = days
        case .comma:
            state.chunk += 1
            state.replaced = []
            state.restLeads = false
        case .and: state.chunk += 1
        case .hour(let minutes): correctCopy(minutes, state.copied, line)
        case .number, .word, .second, .link: break
        }
    }

    // MARK: Jours

    /// Un mois absent se cherche autour de la semaine choisie.
    private func near(month: Int?) -> Date {
        // « Le 30 », dit le 13 : ce mois-ci, pas le mois dernier. Une semaine passée choisie à la main se cherche autour d'elle.
        let isAhead: Bool = month == nil && monday.addingTimeInterval(3 * 86_400) >= PlanningRules.weekStart(for: now, calendar: calendar)
        return calendar.date(byAdding: .day, value: isAhead ? 8 : 3, to: monday) ?? monday
    }

    private func weekday(_ letter: Character) -> Int? {
        switch letter {
        case "l": return 0
        case "m": return lastLetter == 1 ? 2 : 1
        case "j": return 3
        case "v": return 4
        case "s": return 5
        case "d": return 6
        default: return nil
        }
    }

    private mutating func moveToWeek(day: Int, month: Int?, year: Int?) {
        guard let date = ScheduleTextParser.resolveDay(day: day, month: month, year: year, near: near(month: month), calendar: calendar) else { return }
        monday = PlanningRules.weekStart(for: date, calendar: calendar)
        namesWeek = true
    }

    private mutating func moveToWeek(number: Int, year: Int?) {
        let around: Date = near(month: 1)
        let base: Int = calendar.component(.year, from: around)
        let years: [Int] = year.map { [$0] } ?? [base - 1, base, base + 1]
        let options: [Date] = years.compactMap { ScheduleTextParser.numberedWeek(in: "semaine \(number)/\($0)", calendar: calendar) }
        guard let best = options.min(by: { abs($0.timeIntervalSince(around)) < abs($1.timeIntervalSince(around)) }) else { return }
        monday = PlanningRules.weekStart(for: best, calendar: calendar)
        namesWeek = true
    }

    private mutating func add(weekday index: Int, _ state: inout LineState, _ line: Int) {
        lastLetter = index
        // « Lun. 18 janv. », « samedi, 16 janvier » : la même date dite deux fois.
        if state.peek == .comma, case .date(let day, let month?, let year)? = state.second,
           let date = ScheduleTextParser.resolveDay(day: day, month: month, year: year, near: near(month: month), calendar: calendar), ScheduleTextParser.weekdayIndex(date, calendar) == index {
            _ = state.next()
        }
        if case .date(let day, let month, let year)? = state.peek {
            _ = state.next()
            let date: Date? = month == nil && year == nil
                ? ScheduleTextParser.searchDate(day: day, month: nil, weekday: index, anchor: near(month: nil), calendar: calendar)
                : ScheduleTextParser.resolveDay(day: day, month: month, year: year, near: near(month: month), calendar: calendar)
            guard let date = date, ScheduleTextParser.weekdayIndex(date, calendar) == index else {
                unreadable.insert(line)
                return
            }
            add(date, &state, line)
            followsDate = true
            return
        }
        usesWeekday = true
        // « Du 18 au 23, sauf mercredi » : celui de ces dates-là.
        if state.excludes, let same = (days + found.filter { $0.line == line }.map { $0.day }).first(where: { ScheduleTextParser.weekdayIndex($0, calendar) == index }) {
            add(same, &state, line)
            return
        }
        let date: Date = calendar.date(byAdding: .day, value: index, to: monday) ?? monday
        // « samedi 9h-13h, lundi 14h-18h » : un lundi passé, écrit après un samedi à venir, c'est le suivant.
        let isExcluded: Bool = state.excludes && found.contains { $0.line == line && $0.day == calendar.startOfDay(for: date) }
        let isNext: Bool = guessesWeek && !namesWeek && !countsWeeks && !isExcluded && date < calendar.startOfDay(for: now) && (lastWritten.map { $0 > date && $0 >= calendar.startOfDay(for: now) } ?? false)
        // « Lundi 18 repos, vendredi 9h-13h » : le vendredi 22, pas celui de cette semaine.
        if guessesWeek, followsDate, !namesWeek, !countsWeeks, !isExcluded, !state.isSpan, let last = lastWritten, PlanningRules.weekStart(for: last, calendar: calendar) > monday {
            let inWeek: Date = calendar.date(byAdding: .day, value: index, to: PlanningRules.weekStart(for: last, calendar: calendar)) ?? date
            add(inWeek >= last ? inWeek : (calendar.date(byAdding: .day, value: 7, to: inWeek) ?? inWeek), &state, line)
            followsDate = true
            return
        }
        add(isNext ? (calendar.date(byAdding: .day, value: 7, to: date) ?? date) : date, &state, line)
    }

    private mutating func add(_ date: Date, _ state: inout LineState, _ line: Int) {
        let day: Date = calendar.startOfDay(for: date)
        lastWritten = day
        followsDate = false
        state.copied = []
        defer {
            state.lastDay = day
            state.previousIsDay = true
        }
        // « 9h-17h sauf mardi, vendredi 14h-18h » : vendredi n'était pas du lot, l'exception s'arrête là.
        if state.excludes, isOpen, !found.contains(where: { $0.line == line && $0.day == day }) {
            state.excludes = false
            state.replaced = []
        }
        state.lastOff = state.excludes || state.restLeads ? day : nil
        if state.excludes || state.restLeads {
            // « Repos du 18 au 20 » : tous les jours entre les deux.
            var off: [Date] = [day]
            if state.isSpan, let first = state.lastDay, first < day {
                while let next = off.first.flatMap({ calendar.date(byAdding: .day, value: -1, to: $0) }), next > first, off.count < 31 { off.insert(calendar.startOfDay(for: next), at: 0) }
            }
            state.isSpan = false
            if state.names.isEmpty {
                if let heading { freed += off.map { (day: $0, owner: heading) } } else { cancelled.formUnion(off) }
            }
            if state.excludes {
                days.removeAll { off.contains($0) }
                state.waiting.removeAll { off.contains($0) }
                // Dite après les heures : ce qui vient d'être lu pour ce jour ne compte pas.
                if isOpen {
                    found.removeAll { $0.line == line && off.contains($0.day) }
                    state.replaced += off
                }
            }
            return
        }
        let known: Int = days.count
        let isRun: Bool = state.isSpan
        if isOpen && !state.isSpan {
            days = []
            isOpen = false
            guessed = false
        }
        if state.isSpan, let first = state.lastDay {
            state.isSpan = false
            var next: Date = first
            // « du vendredi au lundi » passe par le week-end.
            let last: Date = day < first ? (calendar.date(byAdding: .day, value: 7, to: day) ?? day) : day
            while next < last, let following = calendar.date(byAdding: .day, value: 1, to: next), days.count < 31 {
                next = calendar.startOfDay(for: following)
                days.append(next)
            }
        } else if !days.contains(day) {
            days.append(day)
        }
        if !state.buffer.isEmpty {
            // « 9h-17h du lundi au jeudi » : tous les jours entre les deux.
            state.waiting += isRun ? days.dropFirst(known) : [day]
            state.waitingChunk = state.chunk
        }
    }

    /// « samedi prochain » : le premier samedi après aujourd'hui.
    private mutating func nextOne(_ state: LineState) {
        guard let last = state.lastOff ?? days.last, let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
              let date = ScheduleTextParser.firstDate(onOrAfter: tomorrow, weekday: ScheduleTextParser.weekdayIndex(last, calendar),
                                                      calendar: calendar) else { return }
        // « Fermé mercredi prochain », dit un mercredi : le repos aussi change de semaine.
        if let off = state.lastOff {
            if cancelled.remove(off) != nil { cancelled.insert(date) }
            if days.last == off { days[days.count - 1] = date }
            return
        }
        days[days.count - 1] = date
        guessed = true
    }

    // MARK: Heures

    /// « Dimanche idem mais fin 17h » : l'heure donnée remplace la plus proche des deux.
    private mutating func correctCopy(_ minutes: Int, _ copied: [Date], _ line: Int) {
        for day in copied {
            let spots: [Int] = found.indices.filter { found[$0].line == line && found[$0].day == day }
            guard spots.count == 1, let spot = spots.first else { continue }
            let old: ShiftTimeRange = found[spot].range
            let isEnd: Bool = abs(old.endMinutes - minutes) < abs(old.startMinutes - minutes)
            let start: Int = isEnd ? old.startMinutes : minutes
            let end: Int = isEnd ? minutes : old.endMinutes
            if end > start { found[spot].range = ShiftTimeRange(startMinutes: start, endMinutes: end, crossesMidnight: end > 1440) }
        }
    }

    private mutating func attach(_ range: ShiftTimeRange, _ state: inout LineState, _ line: Int) {
        state.previousIsDay = false
        state.excludes = false
        // « Sauf mercredi 9h-12h » : ces heures-là, ce jour-là.
        if !state.replaced.isEmpty { days = state.replaced }
        state.replaced = []
        state.isSpan = false
        // « Off jeudi, et 12h-20h vendredi à la place » : les heures attendent aussi leur jour après un repos.
        if !state.isRangeFirst, !state.waiting.isEmpty { attachBuffered(&state, line) }
        if !state.isRangeFirst, days.isEmpty, state.hasDayAhead {
            state.buffer.append((range, state.chunk))
            return
        }
        if state.isRangeFirst {
            // « 9h-13h samedi, 14h-18h dimanche » : les heures attendent leur jour.
            // « 9h-17h samedi et dimanche tu fais 10h-14h » : plus aucun jour après, ces heures vont au dernier nommé.
            if !state.hasDayAhead, let last = state.waiting.last ?? (state.buffer.isEmpty ? days.last : nil) {
                if state.waiting.count > 1 { state.waiting.removeLast() }
                attachBuffered(&state, line)
                days = [last]
                found.append(entry(range, day: last, chunk: state.chunk, state, line))
                return
            }
            if !state.waiting.isEmpty { attachBuffered(&state, line) }
            state.buffer.append((range, state.chunk))
            return
        }
        for day in days { found.append(entry(range, day: day, chunk: state.chunk, state, line)) }
        if !days.isEmpty { isOpen = true }
    }

    private mutating func attachBuffered(_ state: inout LineState, _ line: Int) {
        for item in state.buffer {
            for day in state.waiting { found.append(entry(item.0, day: day, chunk: item.1, state, line)) }
        }
        if !state.buffer.isEmpty {
            state.buffer = []
            state.waiting = []
            days = []
            isOpen = false
        }
    }

    private func entry(_ range: ShiftTimeRange, day: Date, chunk: Int, _ state: LineState, _ line: Int) -> Found {
        let close: [String] = state.isYours(chunk) ? [] : state.owners(chunk: chunk)
        return Found(line: line, day: day, range: range, owners: close.isEmpty ? [heading].compactMap { $0 } : close,
                     isHeading: close.isEmpty && heading != nil, isGuessed: guessed)
    }

    /// Ce qui ne vaut que pour la ligne en cours.
    struct LineState {
        private let tokens: [MessageToken]
        private var index: Int = 0
        var chunk: Int = 0
        var names: [(String, Int)] = []
        var buffer: [(ShiftTimeRange, Int)] = []
        var waiting: [Date] = []
        /// Le bout de phrase du dernier jour en attente.
        var waitingChunk: Int = 0
        var lastDay: Date? = nil
        var previousIsDay: Bool = false
        var isSpan: Bool = false
        var excludes: Bool = false
        /// Jours qui viennent de recevoir « idem ».
        var copied: [Date] = []
        /// Jours retirés après coup, qui peuvent recevoir leurs propres heures.
        var replaced: [Date] = []
        var restLeads: Bool = false
        /// Le dernier jour lu comme un repos : « prochain » peut encore le déplacer.
        var lastOff: Date? = nil
        let isRangeFirst: Bool
        /// « tu », « toi » : la ligne te parle, le prénom est celui d'un collègue.
        let isAddressed: Bool
        /// « Samedi : Léa 9h-14h, toi 14h-20h » : à chacun son bout de phrase. Vide sinon.
        private let yourChunks: Set<Int>
        let headingName: String?
        let isOnlyName: Bool
        let startsWithDay: Bool
        private let allNames: [(String, Int, Int)]
        private let ranges: [(Int, Int)]
        /// Bouts de phrase avec un jour ou des heures.
        private let busyChunks: Set<Int>

        init(tokens: [MessageToken]) {
            let useful: [MessageToken] = tokens.filter { $0.isDay || $0.isRange }
            isRangeFirst = (useful.first?.isRange ?? false) && useful.contains { $0.isDay }
            isAddressed = tokens.contains(.second)
            // « Tu fais samedi 16 de 10h à 15h » ouvre aussi sur son jour ; « et dimanche » continue la ligne d'avant.
            startsWithDay = tokens.first?.isDay ?? false || (tokens.first != .and && useful.first?.isDay ?? false)
            var name: String? = nil
            var rest: [MessageToken] = tokens
            if case .name(let first)? = tokens.first {
                let after: MessageToken? = tokens.count > 1 ? tokens[1] : nil
                if after == nil || after == .link || after == .comma || after?.isDay == true || after?.isRange == true {
                    name = first
                    rest = Array(tokens.dropFirst())
                }
            }
            headingName = name
            isOnlyName = name != nil && !rest.contains { $0.isDay || $0.isRange || $0.isHour }
            self.tokens = rest
            var chunk: Int = 0
            var names: [(String, Int, Int)] = []
            var ranges: [(Int, Int)] = []
            var busy: Set<Int> = []
            var yours: Set<Int> = []
            var theirs: Set<Int> = []
            for (position, token) in rest.enumerated() {
                if token == .comma || token == .and { chunk += 1 }
                if case .name(let value) = token { names.append((value, chunk, position)) }
                if token.isRange { ranges.append((chunk, position)) }
                if token.isRange || token.isDay { busy.insert(chunk) }
                if token == .second { yours.insert(chunk) }
                if token.isRange, position > 0, case .name = rest[position - 1] { theirs.insert(chunk) }
            }
            allNames = names
            self.ranges = ranges
            busyChunks = busy
            let mine: Set<Int> = Set(ranges.map { $0.0 }).intersection(yours)
            yourChunks = mine.isEmpty || theirs.subtracting(yours).isEmpty ? [] : mine
        }

        func isYours(_ chunk: Int) -> Bool { return yourChunks.isEmpty ? isAddressed : yourChunks.contains(chunk) }

        /// Les heures viennent juste après, sans autre jour entre les deux.
        var hoursFollow: Bool {
            return tokens[min(index, tokens.count)...].first { $0 != .link && $0 != .word }?.isRange ?? false
        }

        /// Un jour reste à lire sur la ligne.
        var hasDayAhead: Bool { return tokens[min(index, tokens.count)...].contains { $0.isDay } }

        /// Le mot d'après le prochain.
        var second: MessageToken? { return index + 1 < tokens.count ? tokens[index + 1] : nil }

        var peek: MessageToken? { return index < tokens.count ? tokens[index] : nil }

        mutating func next() -> MessageToken? {
            guard index < tokens.count else { return nil }
            let token: MessageToken = tokens[index]
            index += 1
            if !token.isDay && token != .to && token != .link { previousIsDay = false }
            return token
        }

        /// Prénoms écrits dans le même bout de phrase que ces heures, plus la liste qui suit : « 9h-13h : Tom, Marc ».
        func owners(chunk: Int) -> [String] {
            let close: [(String, Int, Int)] = allNames.filter { $0.1 == chunk }
            if ranges.filter({ $0.0 == chunk }).count > 1 {
                let position: Int = index - 1
                return [close.last(where: { $0.2 < position }) ?? close.first].compactMap { $0?.0 }
            }
            var names: [String] = close.map { $0.0 }
            // « Aubin et Léa 9h-13h » : tous ceux nommés juste avant, sauf s'ils ont déjà leurs heures.
            if let first = close.first, let range = ranges.first(where: { $0.0 == chunk }), first.2 < range.1 {
                var spot: Int = first.2
                while spot >= 2, tokens[spot - 1] == .and || tokens[spot - 1] == .comma, let before = allNames.first(where: { $0.2 == spot - 2 }), !ranges.contains(where: { $0.0 == before.1 }) {
                    names.append(before.0)
                    spot -= 2
                }
            }
            var next: Int = chunk + 1
            while !busyChunks.contains(next), let more = allNames.first(where: { $0.1 == next }) {
                names.append(more.0)
                next += 1
            }
            return names
        }
    }
}
