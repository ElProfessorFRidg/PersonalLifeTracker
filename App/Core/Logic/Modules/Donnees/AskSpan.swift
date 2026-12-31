import Foundation

/// « Combien d'heures du 1er au 15 janvier ? », « mon planning du 18 au 24 » : deux dates, une période. Pur.
enum AskSpan {
    private static let past: Set<String> = ["ai", "etais", "avais", "gagnais", "bossais"]

    private static let counts: [String] = ["un", "deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf", "dix"]

    /// « Les 7 derniers jours », « ces trois derniers mois », « les 2 prochaines semaines » : depuis ou jusqu'à ce jour-là.
    private static func rolling(_ text: String, now: Date, calendar: Calendar) -> AskPeriod? {
        let number: String = "(\\d{1,2}|\(counts.joined(separator: "|")))"
        let side: String = "(dernier|derniere|prochain|prochaine)s?"
        guard let found = DonneesText.matches(" (?:les|ces|mes|des) (?:\(number) \(side)|\(side) \(number)) (jours?|semaines?|mois) ", in: text).first, found.count > 5 else { return nil }
        let said: String = found[1].isEmpty ? found[4] : found[1], way: String = found[2].isEmpty ? found[3] : found[2]
        guard let count = Int(said) ?? counts.firstIndex(of: said).map({ $0 + 1 }), count > 0 else { return nil }
        let unit: Calendar.Component = found[5].hasPrefix("mois") ? .month : .day
        let size: Int = found[5].hasPrefix("semaine") ? count * 7 : count
        let today: Date = calendar.startOfDay(for: now)
        if way.hasPrefix("prochain") {
            guard let last = calendar.date(byAdding: unit, value: size, to: today), let end = calendar.date(byAdding: .day, value: 1, to: last) else { return nil }
            return AskPeriod(interval: DateInterval(start: now, end: end), label: "d'ici le \(DonneesText.day(last, calendar: calendar))")
        }
        // Aujourd'hui compte dans « les 7 derniers jours ».
        guard let back = calendar.date(byAdding: unit, value: -size, to: today), let start = unit == .day ? calendar.date(byAdding: .day, value: 1, to: back) : back else { return nil }
        return AskPeriod(interval: DateInterval(start: start, end: FactPeriods.day(now, calendar: calendar).end), label: "depuis le \(DonneesText.day(start, calendar: calendar))")
    }

    /// « Entre Noël et le nouvel an » : deux jours connus par leur nom.
    private static func betweenNames(_ words: [String], now: Date, calendar: Calendar) -> AskPeriod? {
        guard let from = words.firstIndex(of: "entre"), let and = words[from...].firstIndex(of: "et"), and > from + 1, and + 1 < words.count else { return nil }
        let first: [String] = Array(words[(from + 1)..<and]), second: [String] = Array(words[(and + 1)...])
        func named(_ part: [String], _ at: Date, _ future: Bool) -> Date? {
            return AskContext.namesDay(" " + part.joined(separator: " ") + " ") ? AskContext.namedDay(part, now: at, calendar: calendar, future: future) : nil
        }
        let near: [Date] = [false, true].compactMap { named(first, now, $0) }
        guard let start = past.isDisjoint(with: words) ? near.min(by: { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }) : near.first,
              let last = named(second, start, true), last > start, last.timeIntervalSince(start) < 100 * 86_400, let end = calendar.date(byAdding: .day, value: 1, to: last) else { return nil }
        let interval: DateInterval = DateInterval(start: start, end: end)
        return AskPeriod(interval: interval, label: label(interval, calendar: calendar))
    }

    static func read(_ words: [String], now: Date, calendar: Calendar) -> AskPeriod? {
        let text: String = " " + words.joined(separator: " ") + " "
        if let found = rolling(text, now: now, calendar: calendar) ?? betweenNames(words, now: now, calendar: calendar) { return found }
        let months: String = DonneesText.months.map { DonneesText.fold($0) }.joined(separator: "|")
        let days: String = "(?:(?:\(DonneesText.weekdays.joined(separator: "|"))) )?"
        let pattern: String = "(?: du| de| entre le| entre) \(days)(\\d{1,2})(?:er)?(?: (\(months)))?(?: (20\\d\\d))? (?:au|jusqu au|et le|et|a) \(days)(\\d{1,2})(?:er)?(?: (\(months)))?(?: (20\\d\\d))? (?!h |heures? )"
        guard let found = DonneesText.matches(pattern, in: text).first, found.count > 6, let first = Int(found[1]), let last = Int(found[4]), (1...31).contains(first), (1...31).contains(last) else { return nil }
        func month(_ name: String) -> Int? { return DonneesText.months.firstIndex { DonneesText.fold($0) == name }.map { $0 + 1 } }
        // « De 9 à 17 » sans mois ni « du » : des heures.
        if month(found[2]) == nil, month(found[5]) == nil, !text.contains(" du "), !text.contains(" entre le ") { return nil }
        let end: Int? = month(found[5]) ?? (month(found[2]).map { first <= last ? $0 : $0 % 12 + 1 })
        let start: Int? = month(found[2]) ?? end.map { first <= last ? $0 : ($0 + 10) % 12 + 1 }
        let year: Int? = Int(found[6]) ?? Int(found[3])
        guard let interval = nearest(first: first, start: start, last: last, end: end, year: year, words: words, now: now, calendar: calendar) else { return nil }
        return AskPeriod(interval: interval, label: label(interval, calendar: calendar))
    }

    private static func nearest(first: Int, start: Int?, last: Int, end: Int?, year: Int?, words: [String], now: Date, calendar: Calendar) -> DateInterval? {
        let today: DateComponents = calendar.dateComponents([.year, .month], from: now)
        guard let thisYear = today.year, let thisMonth = today.month else { return nil }
        // Fin possible : ce mois-là sur trois ans, ou les trois mois autour d'aujourd'hui.
        let ends: [(year: Int, month: Int)] = end.map { (one: Int) -> [(year: Int, month: Int)] in
            year.map { [(year: $0, month: one)] } ?? (-1...1).map { (year: thisYear + $0, month: one) }
        } ?? (-1...1).map { (offset: Int) -> (year: Int, month: Int) in
            let index: Int = thisYear * 12 + thisMonth - 1 + offset
            return (year: index / 12, month: index % 12 + 1)
        }
        let all: [DateInterval] = ends.compactMap { (one: (year: Int, month: Int)) -> DateInterval? in
            let from: Int = start ?? (first <= last ? one.month : (one.month + 10) % 12 + 1)
            let fromYear: Int = from > one.month ? one.year - 1 : one.year
            guard let a = date(fromYear, from, first, calendar), let b = date(one.year, one.month, last, calendar), a <= b, let after = calendar.date(byAdding: .day, value: 1, to: b) else { return nil }
            return DateInterval(start: a, end: after)
        }
        if !past.isDisjoint(with: words), let gone = all.last(where: { $0.start <= now }) { return gone }
        if AskContext.isAhead(words) || AskContext.namesPlanning(words), let coming = all.first(where: { $0.end > now }) { return coming }
        func gap(_ one: DateInterval) -> TimeInterval { return one.end <= now ? now.timeIntervalSince(one.end) : max(0, one.start.timeIntervalSince(now)) }
        return all.min { gap($0) < gap($1) }
    }

    /// Le 31 février n'existe pas.
    private static func date(_ year: Int, _ month: Int, _ day: Int, _ calendar: Calendar) -> Date? {
        guard let found = calendar.date(from: DateComponents(year: year, month: month, day: day)), calendar.component(.day, from: found) == day else { return nil }
        return found
    }

    private static func label(_ interval: DateInterval, calendar: Calendar) -> String {
        let last: Date = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
        let a: DateComponents = calendar.dateComponents([.day, .month], from: interval.start), b: DateComponents = calendar.dateComponents([.day, .month], from: last)
        func day(_ one: DateComponents) -> String { return one.day == 1 ? "1er" : "\(one.day ?? 0)" }
        func name(_ one: DateComponents) -> String { return DonneesText.months[max(0, min(11, (one.month ?? 1) - 1))] }
        return a.month == b.month ? "du \(day(a)) au \(day(b)) \(name(b))" : "du \(day(a)) \(name(a)) au \(day(b)) \(name(b))"
    }
}
