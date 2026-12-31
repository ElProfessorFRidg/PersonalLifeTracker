import Foundation

/// « Finalement tu commences à 11h samedi au lieu de 10h » : une seule heure, le reste vient du créneau déjà noté ce jour-là. Pur.
enum PlanningAdjust {
    private static let starts: String = "\\b(?:commenc\\w*|vien\\w*|venir|venez|arriv\\w*|debut\\w*|demarr\\w*|embauch\\w*|(?:rdv|rendez[- ]vous)(?! (?:chez|avec|med|dent|kine|a la banque|pour un|perso))|ouvr(?:es?|ez|iras?)|prend\\w* (?:ton |le |votre )?(?:poste|service)|a partir de)\\b"
    private static let ends: String = "\\b(?:fini\\w*|termin\\w*|pars|partir|partiras|sors|debauch\\w*|raccourci\\w*(?=\\s+a\\s+\\d)|fin(?= (?:a |vers )?\\d)|jusqu'?a|(?<!la )ferme(?:s|z|ture)?\\s+(?:(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|demain)\\s+)?a)\\b"

    static func read(_ line: String, known: [DateInterval], now: Date, calendar: Calendar) -> (day: Date, range: ShiftTimeRange)? {
        let folded: String = DonneesText.fold(line).replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "(?:au lieu de|et pas|pas a|plutot que)\\s*(?:a\\s*)?\\d{1,2}\\s*(?:h|:)?\\s*\\d{0,2}", with: " ", options: .regularExpression)
            // « Viens à 10h, tu finiras à la même heure » : l'autre bout ne bouge pas.
            .replacingOccurrences(of: "\\b(?:fini\\w*|fin|termin\\w*|commenc\\w*|debut\\w*|arriv\\w*)\\s+(?:toujours\\s+)?(?:a\\s+la\\s+meme\\s+heure|comme\\s+(?:d.hab(?:itude)?|prevu))\\b", with: " ", options: .regularExpression)
        guard let slot = slot(folded, known: known, now: now, calendar: calendar) else { return nil }
        let day: Date = calendar.startOfDay(for: slot.start)
        let from: Int = minutes(slot.start, calendar)
        let to: Int = from + Int((slot.duration / 60).rounded())
        var isStart: Bool = folded.range(of: starts, options: .regularExpression) != nil
        var isEnd: Bool = folded.range(of: ends, options: .regularExpression) != nil
        if !isStart && !isEnd {
            // « Samedi 11h au lieu de 10h » : l'ancienne heure dit laquelle change. « 1h de plus » : la fin.
            let old: Int? = replaced(line)
            isStart = old == from
            isEnd = old == to || folded.range(of: "\\bde (?:plus|moins)\\b|\\b(?:r?ajout\\w*|enlev\\w*|retir\\w*)\\s+(?:\\d|une )", options: .regularExpression) != nil
        }
        // « Vendredi c'est 16h finalement » : le début, tant que cette heure tombe avant la fin prévue.
        if !isStart && !isEnd, let only = folded.range(of: "^\\W*(?:finalement |du coup |en fait )?(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|demain)(?: \\d{1,2}(?! ?[h:]))?,? (?:finalement |plutot |du coup |en fait )?(?:c'est |ca sera |ce sera )?(?:plutot |a )?\\d{1,2} ?h ?(?:[0-5]\\d)?(?: finalement| plutot| du coup| en fait)?\\W*$", options: .regularExpression),
           folded[only].range(of: "finalement|plutot|du coup|en fait", options: .regularExpression) != nil, let time = clocks(folded).first, abs(time - from) <= 240, time < to {
            isStart = true
        }
        // « On décale samedi d'une heure », « on avance demain de 30 min » : le créneau entier, d'autant.
        if !isStart && !isEnd, let move = shifted(folded) {
            guard from + move >= 0, from + move < 1440 else { return nil }
            return (day, ShiftTimeRange(startMinutes: from + move, endMinutes: to + move, crossesMidnight: to + move > 1440))
        }
        // « Décale demain à 16h » : tout le créneau bouge, sa durée reste.
        if !isStart && !isEnd, folded.range(of: "\\b(?:decal|repouss|avanc)", options: .regularExpression) != nil, moved(folded) == nil {
            let times: [Int] = clocks(folded)
            guard times.count == 1, times[0] != from, times[0] < 1440 else { return nil }
            return (day, ShiftTimeRange(startMinutes: times[0], endMinutes: times[0] + to - from, crossesMidnight: times[0] + to - from > 1440))
        }
        guard isStart != isEnd else { return nil }
        var start: Int = from
        var end: Int = to
        if let move = moved(folded) {
            if isStart { start += move } else { end += move }
        } else {
            let times: [Int] = clocks(folded)
            guard times.count == 1 else { return nil }
            if isStart { start = times[0] } else { end = times[0] <= from ? times[0] + 1440 : times[0] }
        }
        guard start >= 0, start < 1440, end > start, end - start <= 16 * 60, start != from || end != to else { return nil }
        return (day, ShiftTimeRange(startMinutes: start, endMinutes: end, crossesMidnight: end > 1440))
    }

    /// Le créneau du jour nommé, sinon celui du jour où le message est lu. Deux créneaux ce jour-là : rien.
    private static func slot(_ folded: String, known: [DateInterval], now: Date, calendar: Calendar) -> DateInterval? {
        let words: [String] = DonneesText.words(folded)
        let today: Date = calendar.startOfDay(for: now)
        let day: Date
        if words.contains("demain") {
            day = calendar.date(byAdding: .day, value: words.contains("apres") ? 2 : 1, to: today) ?? today
        } else {
            day = DonneesText.weekdayDate(words, now: now, calendar: calendar, future: true) ?? today
        }
        let list: [DateInterval] = known.filter { calendar.isDate($0.start, inSameDayAs: day) && $0.end > now }
        return list.count == 1 ? list[0] : nil
    }

    /// Vrai pour « 30 min plus tard » : aucune heure écrite, mais un créneau noté bouge.
    static func isMove(_ line: String) -> Bool {
        let folded: String = DonneesText.fold(line).replacingOccurrences(of: "’", with: "'")
        return moved(folded) != nil || shifted(folded) != nil
    }

    /// « Décale d'une heure » : plus tard. « Avance d'une heure » : plus tôt.
    private static func shifted(_ folded: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: "\\b(decal\\w*|repouss\\w*|recul\\w*|avanc\\w*)\\b[^\\n\\d]*?\\b(?:de |d')(?:(\\d{1,2})\\s*h(?:eures?)?\\s*(\\d{2})?|(\\d{1,3})\\s*min(?:utes?)?|(une demi[- ]heure)|(une heure))(?!\\s*(?:a|-|plus)\\b)"),
              let m = regex.firstMatch(in: folded, range: NSRange(folded.startIndex..., in: folded)) else { return nil }
        func text(_ i: Int) -> String? { return Range(m.range(at: i), in: folded).map { String(folded[$0]) } }
        var amount: Int = 0
        if let hours = text(2).flatMap({ Int($0) }) { amount = hours * 60 + (text(3).flatMap { Int($0) } ?? 0) }
        if let minutes = text(4).flatMap({ Int($0) }) { amount = minutes }
        if text(5) != nil { amount = 30 }
        if text(6) != nil { amount = 60 }
        if amount == 0 || amount > 240 { return nil }
        return (text(1) ?? "").hasPrefix("avanc") ? -amount : amount
    }

    /// L'heure remplacée : « au lieu de 10h ».
    private static func replaced(_ line: String) -> Int? {
        let folded: String = DonneesText.fold(line)
        guard let found = folded.range(of: "(?:au lieu de|plutot que)\\s*(?:a\\s*)?\\d{1,2}\\s*(?:h|:)\\s*\\d{0,2}", options: .regularExpression) else { return nil }
        return clocks(String(folded[found])).first
    }

    /// « 30 min plus tard », « 1h plus tôt », « 1h de plus ».
    private static func moved(_ folded: String) -> Int? {
        // « Rajoute 1h samedi », « viens 15 min avant demain » : le même sens, dit autrement.
        let length: String = "(\\d{1,2}\\s*(?:h(?:eures?)?|min(?:utes?)?)(?:\\s*\\d{2})?|une demi[- ]heure|une heure)"
        let folded: String = folded.replacingOccurrences(of: "\\br?ajout\\w*\\s+\(length)(?!\\s*(?:a|-|de)\\b)", with: "$1 de plus", options: .regularExpression)
            .replacingOccurrences(of: "\\b(?:enlev|retir)\\w*\\s+\(length)(?!\\s*(?:a|-|de)\\b)", with: "$1 de moins", options: .regularExpression)
            .replacingOccurrences(of: "\\b(?:vien\\w*|venir|venez|arriv\\w*|commenc\\w*)\\s+\(length)\\s+avant\\b(?!\\s+\\d)", with: "viens $1 plus tot", options: .regularExpression)
        guard let regex = try? NSRegularExpression(pattern: "(?:(\\d{1,2})\\s*h(?:eures?)?\\s*(\\d{2})?|(\\d{1,2})\\s*min(?:utes?)?|(une demi[- ]heure)|(une heure))\\s+(?:plus\\s+|de\\s+)(tot|tard|plus|moins)\\b"),
              let m = regex.firstMatch(in: folded, range: NSRange(folded.startIndex..., in: folded)) else { return nil }
        func text(_ i: Int) -> String? { return Range(m.range(at: i), in: folded).map { String(folded[$0]) } }
        var amount: Int = 0
        if let hours = text(1).flatMap({ Int($0) }) { amount = hours * 60 + (text(2).flatMap { Int($0) } ?? 0) }
        if let minutes = text(3).flatMap({ Int($0) }) { amount = minutes }
        if text(4) != nil { amount = 30 }
        if text(5) != nil { amount = 60 }
        return amount == 0 || amount > 480 ? nil : (["tot", "moins"].contains(text(6) ?? "") ? -amount : amount)
    }

    private static func clocks(_ folded: String) -> [Int] {
        guard let regex = try? NSRegularExpression(pattern: "(?<![\\d/])(\\d{1,2})\\s*(?:h(?:eures?)?|:)\\s*(\\d{2})?(?!\\d)|\\b(midi|minuit)\\b") else { return [] }
        return regex.matches(in: folded, range: NSRange(folded.startIndex..., in: folded)).compactMap { (m: NSTextCheckingResult) -> Int? in
            func text(_ i: Int) -> String? { return Range(m.range(at: i), in: folded).map { String(folded[$0]) } }
            if let word = text(3) { return word == "midi" ? 720 : 1440 }
            guard let hour = text(1).flatMap({ Int($0) }), hour <= 24 else { return nil }
            let minute: Int = text(2).flatMap { Int($0) } ?? 0
            return minute < 60 ? hour * 60 + minute : nil
        }
    }

    private static func minutes(_ date: Date, _ calendar: Calendar) -> Int {
        let c: DateComponents = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}
