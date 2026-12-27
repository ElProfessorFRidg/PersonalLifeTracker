import Foundation

/// Ce qu'une copie découpe en plusieurs lignes : le mois en titre, le début et la fin l'un sous l'autre. Remis sur une ligne avant la lecture. Pur.
enum PlanningLines {
    static func joined(_ raw: String) -> String {
        if !raw.contains("\n") { return raw }
        let whole: String = teams(stacked(cells(raw)))
        // « Heure de début : 18:00 », puis « Heure de fin : 23:30 ».
        let time: String = "(\\d{1,2}\\s?(?:h|:)\\s?(?:[0-5]\\d)?)"
        // « 18 L 9-13 », « 19 M R » : une colonne de mois, la date d'abord.
        let column: String = "(?m)^([^\\p{L}\\d\\n]*)(\\d{1,2})[ \\t]+([LMJVSD])(?=[ \\t:]+(?:\\d|R\\b|RH\\b|CP\\b|(?i:repos|off)\\b))"
        let text: String = whole.replacingOccurrences(of: column, with: "$1$3 $2", options: .regularExpression)
            .replacingOccurrences(of: "(?m)^([LMJVSD] \\d{1,2})[ \\t:]+R[ \\t]*$", with: "$1 repos", options: .regularExpression).replacingOccurrences(
            of: "(?im)^[^\\p{L}\\d\\n]*(?:heure\\s+(?:de\\s+)?)?(?:d[ée]but|arriv[ée]e|prise\\s+de\\s+(?:poste|service))\\s*:?\\s*\(time)[^\\S\\n]*\\n[^\\p{L}\\d\\n]*(?:heure\\s+(?:de\\s+)?)?(?:fin|d[ée]part|fin\\s+de\\s+(?:poste|service))\\s*:?\\s*\(time)[^\\S\\n]*$",
            with: "$1-$2", options: .regularExpression)
        return clocks(months(dated(text).components(separatedBy: "\n"))).joined(separator: "\n")
    }

    /// « Équipe A : lundi 6h-14h », « Équipe B : lundi 14h-22h » : deux équipes, comme deux prénoms. Une seule, c'est la tienne.
    private static func teams(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "(?im)^([ \\t]*)(équipe|equipe|groupe)[ \\t]+([A-F]|[1-5])[ \\t]*(?::|$)") else { return text }
        let found: [NSTextCheckingResult] = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        let labels: Set<String> = Set(found.compactMap { Range($0.range(at: 3), in: text).map { text[$0].uppercased() } })
        guard labels.count > 1 else { return text }
        let numbers: [String: String] = ["1": "Un", "2": "Deux", "3": "Trois", "4": "Quatre", "5": "Cinq"]
        var result: String = text
        for match in found.reversed() {
            guard let whole = Range(match.range, in: text), let word = Range(match.range(at: 2), in: text), let label = Range(match.range(at: 3), in: text) else { continue }
            let key: String = text[label].uppercased()
            result.replaceSubrange(whole, with: "\(text[word].lowercased().hasPrefix("g") ? "Groupe" : "Équipe")-\(numbers[key] ?? key) :")
        }
        return result
    }

    /// « | Lundi 18 | 9h | 17h | 1h | » : un tableau copié. Le début et la fin dans deux cases, la pause dans la troisième.
    private static func cells(_ text: String) -> String {
        guard text.contains("|") else { return text }
        return text.components(separatedBy: "\n").map { (line: String) -> String in
            let parts: [String] = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard parts.count >= 3, let first = parts.first, first.contains(where: { $0.isLetter }) || first.contains("/") else { return line }
            let times: [Int?] = parts.dropFirst().map { minutes($0) }
            // Que des heures après le jour : deux, puis au plus une pause et un total. Quatre qui se suivent font deux créneaux.
            guard times.count <= 5, !times.contains(nil), let start = times[0], let end = times[1], start != end else { return line }
            var hours: String = "\(parts[1])-\(parts[2])"
            if times.count >= 4, let again = times[2], let last = times[3], again >= end, last > again { hours += ", \(parts[3])-\(parts[4])" }
            return "\(first) \(hours)"
        }.joined(separator: "\n")
    }

    /// « 9h », « 09:00 », « 30 min » : des minutes. Nil : autre chose.
    private static func minutes(_ cell: String) -> Int? {
        if let short = DonneesText.matches("^(\\d{1,2}) ?min$", in: cell).first { return Int(short[1]) }
        guard let found = DonneesText.matches("^(\\d{1,2}) ?[hH:] ?([0-5]\\d)?$", in: cell).first, let hour = Int(found[1]), hour <= 24 else { return cell == "0" ? 0 : nil }
        return hour * 60 + (found.count > 2 ? Int(found[2]) ?? 0 : 0)
    }

    /// « LUN 18 », « 09:00 », « 13:00 », « 4h00 », chacun sur sa ligne : le début, la fin, la durée. Le jour juste au-dessus.
    private static func stacked(_ text: String) -> String {
        let hour: String = "([01]?\\d|2[0-4])\\s?[h:]\\s?([0-5]\\d)?"
        guard let regex = try? NSRegularExpression(pattern: "(?im)^([ \\t]*(?:lun|mar|mer|jeu|ven|sam|dim)\\p{L}*\\.?[^\\n]*?)[ \\t]*\\n[ \\t]*\(hour)[ \\t]*\\n[ \\t]*\(hour)[ \\t]*(?:\\n[ \\t]*(\\d{1,2})[ \\t]?[h:][ \\t]?([0-5]\\d)?[ \\t]*)?$") else { return text }
        var result: String = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            func number(_ index: Int) -> Int { return Range(match.range(at: index), in: text).flatMap { Int(text[$0]) } ?? 0 }
            guard let whole = Range(match.range, in: text), let day = Range(match.range(at: 1), in: text), ScheduleTextParser.parseRanges(in: String(text[day])).isEmpty else { continue }
            let start: Int = number(2) * 60 + number(3)
            let end: Int = number(4) * 60 + number(5)
            let length: Int = ((end - start) % 1440 + 1440) % 1440
            if match.range(at: 6).location != NSNotFound {
                // Une durée plus courte que le créneau, à une pause près. Sinon, une troisième heure : on ne touche à rien.
                let said: Int = number(6) * 60 + number(7)
                if !(0...120).contains(length - said) || said == 0 { continue }
            }
            guard length > 0 else { continue }
            result.replaceSubrange(whole, with: "\(text[day]) \(String(format: "%d:%02d-%d:%02d", number(2), number(3), number(4), number(5)))")
        }
        return result
    }

    /// « L 18 6h-13h », « M20 : repos » : la lettre et sa date font le jour. Deux lignes au moins, sinon « L 9 14h » serait une date.
    private static func dated(_ text: String) -> String {
        let pattern: String = "(?m)^([^\\p{L}\\d\\n]*)([LMJVSD])[ \\t]*(\\d{1,2})[ \\t]*:?[ \\t]*(?=(?:de[ \\t]+)?\\d{1,2}[ \\t]?(?:h|:)?[ \\t]?(?:[0-5]\\d)?[ \\t]?(?:-|–|→|/|à)[ \\t]?\\d|(?i:repos|off|rh|matin|soir|nuit|aprem|apr[eè]s-midi|ouverture|fermeture|journ[ée]e)\\b)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let names: [String] = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
        let sure: [String: Int] = ["L": 0, "J": 3, "V": 4, "S": 5, "D": 6]
        var found: [(range: Range<String.Index>, letter: String, day: Int)] = []
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let letter = Range(match.range(at: 2), in: text), let day = Range(match.range(at: 3), in: text), let number = Int(text[day]), (1...31).contains(number) else { return text }
            found.append((range: letter.lowerBound..<day.upperBound, letter: String(text[letter]), day: number))
        }
        // Un « M » ne se devine qu'avec un autre jour à côté.
        guard found.count > 1, let anchor = found.first(where: { sure[$0.letter] != nil }), let start = sure[anchor.letter] else { return text }
        var result: String = text
        for one in found.reversed() {
            let index: Int = ((start + one.day - anchor.day) % 7 + 7) % 7
            // Les dates ne suivent pas les lettres : on ne touche à rien.
            if one.letter != names[index].prefix(1).uppercased() { return text }
            result.replaceSubrange(one.range, with: "\(names[index]) \(one.day)")
        }
        return result
    }

    /// « M 19/01 RH » : la date dit si c'est mardi ou mercredi, et 19/01 n'est pas 19 h à 1 h.
    static func datedLetters(_ text: String, now: Date, calendar: Calendar) -> String {
        guard let regex = try? NSRegularExpression(pattern: "(?m)^[^\\p{L}\\d\\n]*([LMJVSD])[ \\t]+(\\d{1,2})/(0\\d|1[0-2])(?![\\dh:])") else { return text }
        var result: String = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let letter = Range(match.range(at: 1), in: text), let first = Range(match.range(at: 2), in: text), let second = Range(match.range(at: 3), in: text),
                  let day = Int(text[first]), let month = Int(text[second]),
                  let date = (-60...120).compactMap({ calendar.date(byAdding: .day, value: $0, to: now) })
                    .first(where: { calendar.component(.day, from: $0) == day && calendar.component(.month, from: $0) == month }) else { continue }
            let name: String = DonneesText.weekdays[calendar.component(.weekday, from: date) - 1]
            if name.hasPrefix(text[letter].lowercased()) { result.replaceSubrange(letter, with: name) }
        }
        return result
    }

    /// « Dentiste lundi de la semaine pro 15h » : la date de ce lundi-là.
    static func nextWeekDay(_ text: String, now: Date, calendar: Calendar) -> String {
        guard let regex = try? NSRegularExpression(pattern: "(?i)\\b(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche) (?:de |dans )?(?:la )?semaine (?:prochaine|pro|suivante)\\b") else { return text }
        let monday: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: now, calendar: calendar), by: 1, calendar: calendar)
        var result: String = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: text), let word = Range(match.range(at: 1), in: text), let weekday = DonneesText.weekdays.firstIndex(of: text[word].lowercased()),
                  let date = calendar.date(byAdding: .day, value: (weekday + 6) % 7, to: monday) else { continue }
            result.replaceSubrange(whole, with: "\(text[word]) \(String(format: "%02d/%02d", calendar.component(.day, from: date), calendar.component(.month, from: date)))")
        }
        return result
    }

    /// « Lundi en 8 », « mardi en quinze » : le jour qui vient, plus une ou deux semaines.
    static func inEight(_ text: String, now: Date, calendar: Calendar) -> String {
        guard text.range(of: " en (?:8|huit|15|quinze)\\b", options: [.regularExpression, .caseInsensitive]) != nil,
              let regex = try? NSRegularExpression(pattern: "(?i)\\b(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche) en (8|huit|15|quinze)\\b(?!\\s?(?:h|:|min|jours?))") else { return text }
        var result: String = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: text), let word = Range(match.range(at: 1), in: text), let count = Range(match.range(at: 2), in: text),
                  let weekday = DonneesText.weekdays.firstIndex(of: text[word].lowercased()) else { continue }
            let next: Int = (weekday + 1 - calendar.component(.weekday, from: now) + 7) % 7
            let far: Int = ["8", "huit"].contains(text[count].lowercased()) ? 7 : 14
            guard let date = calendar.date(byAdding: .day, value: next + far, to: now) else { continue }
            result.replaceSubrange(whole, with: "\(text[word]) \(String(format: "%02d/%02d", calendar.component(.day, from: date), calendar.component(.month, from: date)))")
        }
        return result
    }

    private static let dayThenHour: NSRegularExpression? = try? NSRegularExpression(
        pattern: "(?i)\\b(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|(?:lun|mar|mer|jeu|ven|sam|dim)\\.?)\\s+(\\d{1,2})\\s+(?:à|a)\\s+(?=(\\d{1,2})\\s?(?:h|:)\\s?(?:[0-5]\\d)?(\\s?(?:-|–|/|à|jusqu['’]?[àa]?|,|\\()\\s?\\d)?)")

    /// « Samedi 23 à 7h » : le 23 tombe un samedi, c'est la date, pas 23 h. « Samedi 18 à 22h » reste une plage.
    static func datesFirst(_ text: String, now: Date, calendar: Calendar) -> String {
        guard let regex = dayThenHour else { return text }
        var result: String = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let whole = Range(match.range, in: text), let word = Range(match.range(at: 1), in: text), let first = Range(match.range(at: 2), in: text),
                  let second = Range(match.range(at: 3), in: text), let number = Int(text[first]), let hour = Int(text[second]),
                  hour < number || match.range(at: 4).location != NSNotFound,
                  let weekday = DonneesText.weekdays.firstIndex(where: { $0.hasPrefix(DonneesText.fold(String(text[word].prefix(3)))) }) else { continue }
            let near: [Date] = (-14...45).compactMap { calendar.date(byAdding: .day, value: $0, to: now) }
            guard near.contains(where: { calendar.component(.day, from: $0) == number && calendar.component(.weekday, from: $0) - 1 == weekday }) else { continue }
            result.replaceSubrange(whole, with: "\(DonneesText.weekdays[weekday]) \(number) : ")
        }
        return result
    }

    private static func matches(_ line: String, _ pattern: String) -> Bool {
        return line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// « Janvier », puis « 16 : 10h-18h » : le mois vaut pour les lignes qui suivent.
    private static func months(_ lines: [String]) -> [String] {
        let names: String = "(?:janvier|f[ée]vrier|mars|avril|mai|juin|juillet|ao[uû]t|septembre|octobre|novembre|d[ée]cembre)"
        var month: String? = nil
        return lines.map { (line: String) -> String in
            let clean: String = line.trimmingCharacters(in: .whitespaces)
            if matches(clean, "^(?:(?:mon |ton )?planning (?:de |d['’])?)?\(names)(?: 20\\d{2})?\\s*:?$") {
                month = clean.range(of: names + "(?: 20\\d{2})?", options: [.regularExpression, .caseInsensitive]).map { String(clean[$0]) }
                return ""
            }
            guard let month, let day = clean.range(of: "^\\d{1,2}(?:er)?(?=\\s*(?::|-|–|\\s)\\s*(?:de\\s+)?(?:\\d{1,2}\\s?(?:h|:)|repos|off|r\\s*$|rh\\b|cp\\b))", options: [.regularExpression, .caseInsensitive]) else { return line }
            // « 9 : 30 » serait une heure, pas le 9.
            if matches(clean, "^\\d{1,2}\\s*:\\s*\\d{2}(?!\\s?(?:h|:))") { return line }
            let rest: String = String(clean[day.upperBound...]).replacingOccurrences(of: "^\\s*[:–-]\\s*", with: " : ", options: .regularExpression)
            return "\(clean[day]) \(month)\(rest)"
        }
    }

    /// « 10:00 » puis « 18:00 », seules sur leur ligne : une plage. Deux ou quatre à la suite, sinon on ne devine pas.
    private static func clocks(_ lines: [String]) -> [String] {
        func isClock(_ line: String) -> Bool { return matches(line.trimmingCharacters(in: .whitespaces), "^\\d{1,2}\\s?(?:h|:)\\s?\\d{0,2}$") }
        var result: [String] = []
        var index: Int = 0
        while index < lines.count {
            var end: Int = index
            while end < lines.count, isClock(lines[end]) { end += 1 }
            let count: Int = end - index
            if count == 2 || count == 4 {
                let own: [String] = lines[index..<end].map { $0.trimmingCharacters(in: .whitespaces) }
                for pair in stride(from: 0, to: count, by: 2) { result.append("\(own[pair])-\(own[pair + 1])") }
                index = end
            } else if count > 0 {
                result += lines[index..<end]
                index = end
            } else {
                result.append(lines[index])
                index += 1
            }
        }
        return result
    }
}
