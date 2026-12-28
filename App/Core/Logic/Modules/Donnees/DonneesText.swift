import Foundation

/// Petits outils de texte partagés par les modules Données.
enum DonneesText {
    /// Des minutes en jours de 24 h : « 2 », ou « presque 3 » aux deux tiers du suivant.
    static func roundDays(_ minutes: Int) -> String {
        let whole: Int = minutes / 1440
        return minutes % 1440 >= 960 ? "presque \(whole + 1)" : "\(whole)"
    }

    /// « lundi, mardi et jeudi ».
    static func joined(_ parts: [String]) -> String {
        guard parts.count > 1, let last = parts.last else { return parts.first ?? "" }
        return parts.dropLast().joined(separator: ", ") + " et " + last
    }

    static let months: [String] = ["janvier", "février", "mars", "avril", "mai", "juin",
                                   "juillet", "août", "septembre", "octobre", "novembre", "décembre"]
    /// Index = `weekday` du calendrier moins 1.
    static let weekdays: [String] = ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]

    /// « 5 % », « 7,5 % ».
    static func percentText(_ value: Double) -> String {
        let number: String = value == value.rounded() ? "\(Int(value))" : String(value).replacingOccurrences(of: ".", with: ",")
        return number + "\u{00A0}%"
    }

    /// Minuscules, sans accents, apostrophes droites, espaces simples.
    static func fold(_ text: String) -> String {
        let plain: String = text
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
            .replacingOccurrences(of: "œ", with: "oe")
        return plain.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Mots du texte replié (lettres et chiffres).
    static func words(_ text: String) -> [String] {
        return fold(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { String($0) }
    }

    /// Un des débuts de mots est présent.
    static func hasStem(_ words: [String], _ stems: [String]) -> Bool {
        return words.contains(where: { (w: String) -> Bool in stems.contains(where: { w.hasPrefix($0) }) })
    }

    /// Toutes les captures d'une expression régulière (groupe absent = chaîne vide). Premier élément : le texte trouvé.
    static func matches(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        let ns: NSString = text as NSString
        let found: [NSTextCheckingResult] = regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        return found.map { (m: NSTextCheckingResult) -> [String] in
            return (0..<m.numberOfRanges).map { (i: Int) -> String in
                let r: NSRange = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
        }
    }

    /// "samedi 14 novembre", dans le calendrier donné.
    static func day(_ date: Date, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.weekday, .day, .month], from: date)
        let w: String = weekdays[max(0, min(6, (c.weekday ?? 1) - 1))]
        let m: String = months[max(0, min(11, (c.month ?? 1) - 1))]
        return ordinal("\(w) \(c.day ?? 0) \(m)")
    }

    /// « 1 janvier » devient « 1er janvier ». À n'appliquer qu'à un texte de date (« du 1 au 7 mars » compris).
    /// « du 10 au 15 février », « du 28 février au 3 mars », ou « lundi 10 février » pour un seul jour.
    static func span(_ first: Date, _ last: Date, calendar: Calendar) -> String {
        if calendar.isDate(first, inSameDayAs: last) { return day(first, calendar: calendar) }
        let isSameMonth: Bool = calendar.isDate(first, equalTo: last, toGranularity: .month)
        let start: String = Formatting.formatter(isSameMonth ? "d" : "d MMMM", calendar: calendar).string(from: first)
        return ordinal("du \(start) au \(Formatting.formatter("d MMMM", calendar: calendar).string(from: last))")
    }

    static func ordinal(_ text: String) -> String {
        let pattern: String = "\\b1 (?=au |janv|févr|mars|avr|mai|juin|juil|août|sept|oct|nov|déc)"
        return text.replacingOccurrences(of: pattern, with: "1er ", options: .regularExpression)
    }

    /// "lundi 16 novembre", "vendredi 1er janvier".
    static func dayTitle(_ date: Date, calendar: Calendar) -> String {
        return ordinal(Formatting.dayTitle(date, calendar: calendar))
    }

    /// "aujourd'hui", "hier", "demain", sinon "lundi 16 novembre".
    static func nearDay(_ date: Date, now: Date = Date(), calendar: Calendar) -> String {
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 99
        switch days {
        case 0: return "aujourd'hui"
        case 1: return "demain"
        case -1: return "hier"
        default: return dayTitle(date, calendar: calendar)
        }
    }

    /// « 8 h faites, 4 h prévues », « 8 h faites, rien de prévu ».
    static func doneAndAhead(_ done: Int, _ ahead: Int) -> String {
        return "\(done > 0 ? "\(Formatting.duration(minutes: done)) faites" : "Rien de fait"), \(ahead > 0 ? "\(Formatting.duration(minutes: ahead)) prévues" : "rien de prévu")"
    }

    /// "Du 16 au 22 novembre", "Du 1er au 7 mars".
    static func weekTitle(_ monday: Date, calendar: Calendar) -> String {
        return ordinal(PlanningRules.weekTitle(weekStart: monday, calendar: calendar))
    }

    /// Espaces insécables : « 4 h 49 » ne se coupe jamais en fin de ligne.
    static func glued(_ text: String) -> String {
        return text.replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// « service-public F3053 » ne se coupe jamais au tiret ni avant sa référence.
    static func wholeSource(_ text: String) -> String {
        return text.replacingOccurrences(of: "service-public ", with: "service\u{2011}public\u{00A0}")
    }

    private static let units: Set<String> = ["h", "min", "m", "km", "€", "%"]
    private static let marks: Set<String> = [":", "?", "!", ";", "»"]
    /// Après un nombre, ces mots commencent autre chose : la ligne peut couper là.
    private static let links: Set<String> = [
        "à", "et", "ou", "puis", "contre", "de", "des", "du", "dans", "avant", "après", "par", "en", "pour", "avec", "sans", "le", "la", "les",
        "au", "aux", "chez", "dès", "si", "mais", "sur", "sous", "que", "qui", "net", "nets", "brut", "bruts", "près"
    ]

    /// Un nombre et ce qu'il compte restent ensemble dans une phrase : « 7 h 35 », « 1 session », « 4 sur 5 ». Un « ? » ne part jamais seul à la ligne.
    static func kept(_ text: String) -> String {
        if !text.contains(" ") { return text }
        let words: [Substring] = text.split(separator: " ", omittingEmptySubsequences: false)
        var result: String = String(words[0])
        for i in 1..<words.count {
            let isAfterNumber: Bool = words[i - 1].last?.isNumber ?? false
            let isUnit: Bool = isAfterNumber && units.contains(words[i].trimmingCharacters(in: .punctuationCharacters.subtracting(CharacterSet(charactersIn: "%"))))
            let isMinutes: Bool = i > 1 && words[i - 1] == "h" && (words[i - 2].last?.isNumber ?? false) && (words[i].first?.isNumber ?? false)
            let isCounted: Bool = isAfterNumber && words[i - 1].allSatisfy { $0.isNumber } && isCountedWord(words[i])
            let isShare: Bool = isAfterNumber && words[i] == "sur" && i + 1 < words.count && (words[i + 1].first?.isNumber ?? false)
            let isShareEnd: Bool = i > 1 && words[i - 1] == "sur" && (words[i - 2].last?.isNumber ?? false) && (words[i].first?.isNumber ?? false)
            let isMark: Bool = marks.contains(String(words[i])) || words[i - 1] == "«"
            result += (isUnit || isMinutes || isCounted || isShare || isShareEnd || isMark ? "\u{00A0}" : " ") + words[i]
        }
        return result
    }

    private static func isCountedWord(_ word: Substring) -> Bool {
        guard let first = word.first, first.isLetter else { return false }
        return word.count <= 12 && !links.contains(word.lowercased())
    }

    private static let shortWords: Set<String> = [
        "janv", "févr", "avr", "juil", "sept", "oct", "nov", "déc", "lun", "mar", "mer", "jeu", "ven", "sam", "dim", "etc", "env"
    ]

    /// Une étiquette d'une seule phrase ne finit pas par un point. « 5 janv. » garde le sien, deux phrases aussi.
    /// Et une étiquette qui commence par un jour prend sa majuscule.
    static func label(_ raw: String) -> String {
        // Le jour en tout premier seulement : « 14 h, samedi » n'a pas de majuscule à prendre.
        let first: String = String(raw.prefix { $0.isLetter })
        let text: String = weekdays.contains(first) ? capitalized(raw) : raw
        if !text.contains(".") { return text }
        return text.components(separatedBy: "\n").map { (line: String) -> String in
            guard line.hasSuffix("."), !line.hasSuffix("..") else { return line }
            let body: String = String(line.dropLast())
            for mark in [". ", "? ", "! ", ".\u{00A0}"] where body.contains(mark) { return line }
            let last: String = body.split(whereSeparator: { $0 == " " || $0 == "\u{00A0}" }).last.map { String($0).lowercased() } ?? ""
            return shortWords.contains(last) ? line : body
        }.joined(separator: "\n")
    }

    /// Première lettre en majuscule, le reste inchangé.
    static func capitalized(_ text: String) -> String {
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "14/11/2026".
    static func shortDate(_ date: Date, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%02d/%02d/%04d", c.day ?? 0, c.month ?? 0, c.year ?? 0)
    }

    static func plural(_ n: Int, _ one: String, _ many: String) -> String {
        return "\(n) \(n > 1 ? many : one)"
    }

    /// Jour nommé dans le texte, au plus tôt aujourd'hui (futur) ou au plus tard aujourd'hui (passé).
    static func weekdayDate(_ words: [String], now: Date, calendar: Calendar, future: Bool) -> Date? {
        guard let index = weekdays.firstIndex(where: { words.contains($0) || words.contains($0 + "s") }) else { return nil }
        let today: Date = calendar.startOfDay(for: now)
        let current: Int = calendar.component(.weekday, from: today) - 1
        let delta: Int = future ? (index - current + 7) % 7 : -((current - index + 7) % 7)
        return calendar.date(byAdding: .day, value: delta, to: today)
    }
}
