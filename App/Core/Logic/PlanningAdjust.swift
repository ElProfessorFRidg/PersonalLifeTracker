import Foundation

/// « Finalement tu commences à 11h samedi au lieu de 10h » : une seule heure, le reste vient du créneau déjà noté ce jour-là. Pur.
enum PlanningAdjust {
    private static let starts: String = "\\b(?:commenc\\w*|vien\\w*|venir|venez|arriv\\w*|debut\\w*|demarr\\w*|embauch\\w*|a partir de)\\b"
    private static let ends: String = "\\b(?:fini\\w*|termin\\w*|pars|partir|partiras|sors|debauch\\w*|jusqu'?a)\\b"

    static func read(_ line: String, known: [DateInterval], now: Date, calendar: Calendar) -> (day: Date, range: ShiftTimeRange)? {
        let folded: String = DonneesText.fold(line).replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "(?:au lieu de|et pas|pas a|plutot que)\\s*(?:a\\s*)?\\d{1,2}\\s*(?:h|:)?\\s*\\d{0,2}", with: " ", options: .regularExpression)
        let isStart: Bool = folded.range(of: starts, options: .regularExpression) != nil
        let isEnd: Bool = folded.range(of: ends, options: .regularExpression) != nil
        guard isStart != isEnd, let slot = slot(folded, known: known, now: now, calendar: calendar) else { return nil }
        let day: Date = calendar.startOfDay(for: slot.start)
        let from: Int = minutes(slot.start, calendar)
        let to: Int = from + Int((slot.duration / 60).rounded())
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

    /// « 30 min plus tard », « 1h plus tôt ».
    private static func moved(_ folded: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: "(?:(\\d{1,2})\\s*h(?:eures?)?\\s*(\\d{2})?|(\\d{1,2})\\s*min(?:utes?)?|(une demi[- ]heure)|(une heure))\\s+plus\\s+(tot|tard)"),
              let m = regex.firstMatch(in: folded, range: NSRange(folded.startIndex..., in: folded)) else { return nil }
        func text(_ i: Int) -> String? { return Range(m.range(at: i), in: folded).map { String(folded[$0]) } }
        var amount: Int = 0
        if let hours = text(1).flatMap({ Int($0) }) { amount = hours * 60 + (text(2).flatMap { Int($0) } ?? 0) }
        if let minutes = text(3).flatMap({ Int($0) }) { amount = minutes }
        if text(4) != nil { amount = 30 }
        if text(5) != nil { amount = 60 }
        return amount == 0 || amount > 480 ? nil : (text(6) == "tot" ? -amount : amount)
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
