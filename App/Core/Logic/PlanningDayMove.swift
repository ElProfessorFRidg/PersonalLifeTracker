import Foundation

/// « Viens dimanche à la place de vendredi, mêmes horaires » : le créneau déjà noté change de jour. Pur.
struct PlanningDayMove {
    /// Le reste du message, sans la phrase lue.
    let rest: String
    let from: [Date]
    let to: [(day: Date, range: ShiftTimeRange)]
    /// « Mêmes horaires » n'est pas écrit : les heures sont supposées.
    let isGuessed: Bool

    private static let day: String = "(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|demain)"

    /// Le premier groupe est l'ancien jour, sauf `isReversed`.
    private static let patterns: [(regex: NSRegularExpression, isReversed: Bool)] = {
        let list: [(pattern: String, isReversed: Bool)] = [
            // « Dimanche au lieu de vendredi ».
            ("\\b\(day)\\b[^\\d]{0,30}?\\b(?:au lieu d[eu]|a la place d[eu]|plutot que)\\s+(?:le |ton )?\(day)\\b", true),
            // « Vendredi devient dimanche », « ton service de samedi passe à dimanche ».
            ("\\b\(day)\\b[^\\d]{0,20}?\\b(?:devien\\w*|pass\\w*|bascul\\w*|decal\\w*|deplac\\w*|report\\w*|repouss\\w*|avanc\\w*)\\s+(?:a |au |sur )?(?:le )?\(day)\\b", false),
            // « Je décale vendredi à dimanche », « échanger ton vendredi avec dimanche ».
            ("\\b(?:decal\\w*|deplac\\w*|report\\w*|repouss\\w*|avanc\\w*|bascul\\w*|echang\\w*|pass\\w*)\\b[^\\d]{0,30}?\\b\(day)\\s+(?:a|au|sur|avec|contre|pour)\\s+(?:le |ton )?\(day)\\b", false),
            // « Tu viens pas vendredi, viens dimanche à la place », « vendredi annulé, dimanche mêmes horaires ».
            ("\\b(?:pas|plus|annul\\w*)\\s+(?:le )?\(day)\\b[^\\d]{0,40}?\\b\(day)\\b[^\\d]{0,20}?\\b(?:a la place|memes? (?:horaires?|heures?))\\b", false),
            // « On inverse samedi et dimanche » : un seul des deux est noté, l'autre sens est essayé aussi.
            ("\\b(?:invers\\w*|interverti\\w*|permut\\w*)\\s+(?:le |ton )?\(day)\\s+et\\s+(?:le |ton )?\(day)\\b", false),
            ("\\b(?:invers\\w*|interverti\\w*|permut\\w*)\\s+(?:le |ton )?\(day)\\s+et\\s+(?:le |ton )?\(day)\\b", true),
            ("\\b\(day)\\b[^\\d]{0,20}?\\bannul\\w*[^\\d]{0,30}?\\b\(day)\\b[^\\d]{0,20}?\\b(?:a la place|memes? (?:horaires?|heures?))\\b", false)
        ]
        return list.compactMap { (one: (pattern: String, isReversed: Bool)) -> (regex: NSRegularExpression, isReversed: Bool)? in
            (try? NSRegularExpression(pattern: one.pattern)).map { (regex: $0, isReversed: one.isReversed) }
        }
    }()

    static func find(_ text: String, known: [DateInterval], now: Date, calendar: Calendar) -> PlanningDayMove? {
        if known.isEmpty { return nil }
        var kept: [String] = []
        var from: [Date] = []
        var to: [(day: Date, range: ShiftTimeRange)] = []
        for line in text.components(separatedBy: "\n") {
            guard let move = one(line, known: known, now: now, calendar: calendar), !from.contains(move.from) else {
                kept.append(line)
                continue
            }
            from.append(move.from)
            to.append((day: move.to, range: move.range))
        }
        return from.isEmpty ? nil : PlanningDayMove(rest: kept.joined(separator: "\n"), from: from, to: to,
                                                    isGuessed: !DonneesText.fold(text).contains("meme"))
    }

    private static func one(_ line: String, known: [DateInterval], now: Date, calendar: Calendar) -> (from: Date, to: Date, range: ShiftTimeRange)? {
        let folded: String = DonneesText.fold(line).replacingOccurrences(of: "’", with: "'")
        // Des heures ou une date écrites : la lecture normale s'en charge.
        if folded.contains(where: { $0.isNumber }) { return nil }
        // Trois jours sur la ligne : lequel remplace lequel ?
        let named: [String] = DonneesText.words(folded).filter { $0 == "demain" || DonneesText.weekdays.contains($0) }
        guard named.count == 2 else { return nil }
        for (regex, isReversed) in patterns {
            guard let m = regex.firstMatch(in: folded, range: NSRange(folded.startIndex..., in: folded)),
                  let first = Range(m.range(at: 1), in: folded), let second = Range(m.range(at: 2), in: folded) else { continue }
            let old: String = String(folded[isReversed ? second : first])
            let new: String = String(folded[isReversed ? first : second])
            guard let oldDay = date(old, now: now, calendar: calendar), let newDay = date(new, now: now, calendar: calendar), oldDay != newDay else { return nil }
            let slots: [DateInterval] = known.filter { calendar.isDate($0.start, inSameDayAs: oldDay) && $0.end > now }
            if slots.isEmpty { continue }
            // Le nouveau jour doit être libre : sinon c'est un échange, à relire.
            guard slots.count == 1, !known.contains(where: { calendar.isDate($0.start, inSameDayAs: newDay) }) else { return nil }
            let c: DateComponents = calendar.dateComponents([.hour, .minute], from: slots[0].start)
            let start: Int = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            let end: Int = start + Int((slots[0].duration / 60).rounded())
            return (oldDay, newDay, ShiftTimeRange(startMinutes: start, endMinutes: end, crossesMidnight: end > 1440))
        }
        return nil
    }

    /// « Vendredi 9h-13h au lieu de samedi 10h-18h » : les nouvelles heures sont écrites. Le texte sans l'ancien jour, et cet ancien jour.
    static func replaced(_ text: String, week: Date, guessesWeek: Bool, now: Date, calendar: Calendar) -> (rest: String, days: [Date])? {
        let hour: String = "\\d{1,2} ?(?:h|:)? ?(?:[0-5]\\d)?"
        let old: String = "(?i)[ \\t]*\\(?\\b(?:au lieu d[eu]|[àa] la place d[eu]|plut[ôo]t que)[ \\t]+(?:le |ton )?\(day)\\b"
        guard let regex = try? NSRegularExpression(pattern: old + "([ \\t]+(?:de )?\(hour)[ \\t]*(?:-|–|à|a)[ \\t]*\(hour))?"), let monday = calendar.dateInterval(of: .weekOfYear, for: week)?.start else { return nil }
        var lines: [String] = []
        var days: [Date] = []
        for line in text.components(separatedBy: "\n") {
            guard line.contains(where: { $0.isNumber }), let found = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let whole = Range(found.range, in: line), let word = Range(found.range(at: 1), in: line) else { lines.append(line); continue }
            let name: String = DonneesText.fold(String(line[word]))
            let before: String = String(line[..<whole.lowerBound])
            // Les heures d'avant sont les nouvelles : celles qui suivent partent avec l'ancien jour.
            let hasNew: Bool = before.contains(where: { $0.isNumber })
            let cut: String.Index = hasNew ? whole.upperBound : (Range(found.range(at: 2), in: line)?.lowerBound ?? whole.upperBound)
            let index: Int? = DonneesText.weekdays.firstIndex(of: name).map { ($0 + 6) % 7 }
            let chosen: Date? = guessesWeek || index == nil ? date(name, now: now, calendar: calendar) : index.flatMap { calendar.date(byAdding: .day, value: $0, to: monday) }
            guard let oldDay = chosen else { lines.append(line); continue }
            lines.append(before + line[cut...])
            days.append(oldDay)
        }
        let rest: String = lines.joined(separator: "\n")
        if days.isEmpty || regex.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)) != nil { return nil }
        return (rest, days)
    }

    private static func date(_ word: String, now: Date, calendar: Calendar) -> Date? {
        let today: Date = calendar.startOfDay(for: now)
        if word == "demain" { return calendar.date(byAdding: .day, value: 1, to: today) }
        return DonneesText.weekdayDate([word], now: now, calendar: calendar, future: true).map { calendar.startOfDay(for: $0) }
    }
}
