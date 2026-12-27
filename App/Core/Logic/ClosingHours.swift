import Foundation

/// « Mercredi 14h-fermeture » : l'heure de fermeture vient de tes créneaux déjà notés. Pur.
enum ClosingHours {
    struct Filled: Equatable {
        var text: String
        /// Fins et débuts proposés, en minutes.
        var ends: Set<Int> = []
        var starts: Set<Int> = []
        var isEmpty: Bool { return ends.isEmpty && starts.isEmpty }
    }

    private static let time: String = "\\d{1,2}\\s?(?:h|:)\\s?(?:[0-5]\\d)?"
    private static let link: String = "\\s*(?:-+>?|–|—|/|>|→|à|a|jusqu['’]\\s?(?:à|a))?\\s*(?:la\\s+|l['’])?"
    private static let closing: String = "(?:fermeture|ferm\\.?|close|fin\\s+d[ue]\\s+service)\\b(?!\\s*\\(?\\s*(?:à\\s+)?\\d)"
    private static let opening: String = "(?:\\bde\\s+)?(?:\\bl['’]\\s?)?\\b(?:ouverture|ouv\\.?)"
    private static let pattern: NSRegularExpression? = try? NSRegularExpression(
        pattern: "(?i)(?<![\\d:/-])(\(time))\(link)\(closing)|(\(opening))\\s*(?:-+>?|–|—|/|>|→|à|a|jusqu['’]\\s?(?:à|a))\\s*(?:la\\s+)?(?:(\(time))|\(closing))")

    /// L'heure la plus fréquente. Deux fois au moins, sinon c'est un hasard.
    private static func usual(_ minutes: [Int], prefersLate: Bool) -> Int? {
        let counts: [Int: Int] = minutes.reduce(into: [:]) { $0[$1, default: 0] += 1 }
        return counts.filter { $0.value >= 2 }.max { (a: (key: Int, value: Int), b: (key: Int, value: Int)) -> Bool in
            a.value != b.value ? a.value < b.value : (prefersLate ? a.key < b.key : a.key > b.key)
        }?.key
    }

    /// Fin habituelle le soir, ce jour de la semaine s'il est connu. `weekday` : 0 = lundi.
    static func close(_ known: [DateInterval], weekday: Int?, calendar: Calendar) -> Int? {
        func ends(_ list: [DateInterval]) -> [Int] {
            return list.map { (one: DateInterval) -> Int in
                let clock: Int = calendar.component(.hour, from: one.end) * 60 + calendar.component(.minute, from: one.end)
                return calendar.isDate(one.start, inSameDayAs: one.end) ? clock : clock + 1440
            }
        }
        // Le dimanche ferme parfois à midi : ce jour-là compte tel quel.
        let same: [DateInterval] = weekday.map { (day: Int) in known.filter { ScheduleTextParser.weekdayIndex($0.start, calendar) == day } } ?? []
        let latest: Int = ends(same).max() ?? 0
        return usual(ends(same).filter { $0 >= latest - 60 }, prefersLate: true) ?? usual(ends(known).filter { $0 >= 18 * 60 }, prefersLate: true)
    }

    static func open(_ known: [DateInterval], weekday: Int?, calendar: Calendar) -> Int? {
        func starts(_ list: [DateInterval]) -> [Int] {
            return list.map { calendar.component(.hour, from: $0.start) * 60 + calendar.component(.minute, from: $0.start) }.filter { $0 <= 11 * 60 }
        }
        let same: [DateInterval] = weekday.map { (day: Int) in known.filter { ScheduleTextParser.weekdayIndex($0.start, calendar) == day } } ?? []
        return usual(starts(same), prefersLate: false) ?? usual(starts(known), prefersLate: false)
    }

    /// « 18h jusqu'à la fermeture » : 18 h est un début, même si l'heure de fermeture n'est pas connue.
    static func isOpenEnded(_ line: String) -> Bool {
        return pattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    static func filled(_ text: String, known: [DateInterval], calendar: Calendar) -> Filled {
        var result: Filled = Filled(text: text)
        let range: NSRange = NSRange(text.startIndex..., in: text)
        guard !known.isEmpty, let found = pattern?.matches(in: text, range: range), !found.isEmpty else { return result }
        func written(_ minutes: Int) -> String { return String(format: "%dh%02d", minutes / 60 % 24, minutes % 60) }
        for match in found.reversed() {
            guard let whole = Range(match.range, in: text) else { continue }
            // Le dernier jour écrit avant l'heure, sur la même ligne.
            let line: Substring = text[..<whole.lowerBound].split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
            let day: Int? = DonneesText.words(String(line)).compactMap { ScheduleTextParser.weekday(ofWord: $0) }.last
            func group(_ index: Int) -> String? { return Range(match.range(at: index), in: text).map { text[$0].trimmingCharacters(in: .whitespaces) } }
            var from: String? = group(1)
            var to: String? = group(3)
            var added: (start: Int?, end: Int?) = (nil, nil)
            if from == nil, let minutes = open(known, weekday: day, calendar: calendar) {
                from = written(minutes)
                added.start = minutes
            }
            if to == nil, let minutes = close(known, weekday: day, calendar: calendar) {
                to = written(minutes)
                added.end = minutes
            }
            guard let start = from, let end = to else { continue }
            result.text.replaceSubrange(whole, with: "\(start)-\(end)")
            if let minutes = added.start { result.starts.insert(minutes) }
            if let minutes = added.end { result.ends.insert(minutes) }
        }
        return result
    }
}
