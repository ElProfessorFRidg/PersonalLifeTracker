import Foundation

/// « Lundi matin, mardi aprem, samedi fermeture » : sans heures, celles que tu fais d'habitude à ce moment-là. Pur.
enum MomentHours {
    enum Moment: CaseIterable {
        case morning, afternoon, evening, wholeDay, opening, closing

        fileprivate var pattern: String {
            switch self {
            case .morning: return "matin(?:ée)?"
            case .afternoon: return "aprem|apr[eè]s[- ]midi"
            case .evening: return "soir(?:ée)?"
            case .wholeDay: return "(?:toute la |la )?journ[ée]e(?: compl[eè]te| enti[eè]re)?"
            case .opening: return "ouverture|ouv"
            case .closing: return "fermeture|ferm"
            }
        }
    }

    private static let day: String = "(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|lun|mar|mer|jeu|ven|sam|dim|demain)\\b\\.?(?:\\s+\\d{1,2}(?:/\\d{1,2})?(?!\\s?h|\\s?:\\s?\\d|\\d)(?:\\s+(?:janv|f[ée]vr|mars|avr|mai|juin|juil|ao[uû]t|sept|oct|nov|d[ée]c)[a-zéû]*)?)?"
    /// Un jour, son moment, et rien d'autre qui donne une heure ou un repos avant le jour suivant.
    private static let regexes: [(moment: Moment, regex: NSRegularExpression)] = Moment.allCases.compactMap { (moment: Moment) -> (moment: Moment, regex: NSRegularExpression)? in
        let other: String = "\\d|repos|off\\b|libre|pas\\b|annul|cong[ée]"
        let pattern: String = "(?im)(\(day)\\s*:?\\s*(?:(?:le|la|l['’]|en|de|du|au)\\s*)?(?:\(moment.pattern)))(?![\\p{L}])(?!(?:(?!\(day))[^\\n])*?(?:\(other)))"
        return (try? NSRegularExpression(pattern: pattern)).map { (moment: moment, regex: $0) }
    }

    /// Une plage faite deux fois au moins à ce moment, ce jour-là d'abord. nil : rien d'habituel.
    static func usual(_ moment: Moment, known: [DateInterval], weekday: Int?, calendar: Calendar) -> (start: Int, end: Int)? {
        func range(_ one: DateInterval) -> (start: Int, end: Int) {
            let start: Int = calendar.component(.hour, from: one.start) * 60 + calendar.component(.minute, from: one.start)
            return (start, start + Int(one.duration / 60))
        }
        func best(_ list: [DateInterval]) -> (start: Int, end: Int)? {
            let all: [(start: Int, end: Int)] = list.map { range($0) }
            let first: Int = all.map { $0.start }.min() ?? 0
            let last: Int = all.map { $0.end }.max() ?? 0
            let kept: [(start: Int, end: Int)] = all.filter { (one: (start: Int, end: Int)) -> Bool in
                switch moment {
                case .morning: return one.start < 11 * 60 + 30 && one.end <= 15 * 60
                case .afternoon: return one.start >= 11 * 60 + 30 && one.start < 16 * 60
                case .evening: return one.start >= 16 * 60
                case .wholeDay: return one.start <= 11 * 60 && one.end - one.start >= 6 * 60
                case .opening: return one.start == first && one.start <= 11 * 60
                case .closing: return one.end >= last - 30 && one.end >= 18 * 60
                }
            }
            let counts: [String: Int] = kept.reduce(into: [:]) { $0["\($1.start)-\($1.end)", default: 0] += 1 }
            return kept.filter { counts["\($0.start)-\($0.end)", default: 0] >= 2 }
                .max { (a: (start: Int, end: Int), b: (start: Int, end: Int)) -> Bool in
                    let one: Int = counts["\(a.start)-\(a.end)", default: 0]
                    let two: Int = counts["\(b.start)-\(b.end)", default: 0]
                    return one == two ? a.start > b.start : one < two
                }
        }
        let same: [DateInterval] = weekday.map { (day: Int) in known.filter { ScheduleTextParser.weekdayIndex($0.start, calendar) == day } } ?? []
        return best(same) ?? best(known)
    }

    static func filled(_ text: String, known: [DateInterval], calendar: Calendar) -> ClosingHours.Filled {
        var result: ClosingHours.Filled = ClosingHours.Filled(text: text)
        // Une discussion parle aussi de sorties : « samedi soir » n'y est pas un créneau.
        if known.isEmpty || text.contains("?") || PlanningChatLog.isChat(text, calendar: calendar) { return result }
        for (moment, regex) in regexes {
            for match in regex.matches(in: result.text, range: NSRange(result.text.startIndex..., in: result.text)).reversed() {
                guard let said = Range(match.range(at: 1), in: result.text) else { continue }
                // « 9h-13h samedi matin » : les heures sont devant.
                let line: Substring = result.text[..<said.lowerBound].split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
                let lead: String = String(line)
                let isLed: Bool = !DonneesText.matches("^\\D*\\d{1,2}\\s?(?:h|:)", in: lead).isEmpty && DonneesText.words(lead).allSatisfy { ScheduleTextParser.weekday(ofWord: $0) == nil }
                if isLed { continue }
                let weekday: Int? = DonneesText.words(String(result.text[said])).compactMap { ScheduleTextParser.weekday(ofWord: $0) }.first
                guard let hours = usual(moment, known: known, weekday: weekday, calendar: calendar) else { continue }
                result.text.insert(contentsOf: String(format: " %dh%02d-%dh%02d", hours.start / 60, hours.start % 60, hours.end / 60 % 24, hours.end % 60), at: said.upperBound)
                result.starts.insert(hours.start)
                result.ends.insert(hours.end)
            }
        }
        return result
    }
}
