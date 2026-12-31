import Foundation

/// « Semaine paire : lundi 9h-17h, semaine impaire : jeudi 14h-20h » : deux semaines qui se relaient. Pur.
struct PlanningPairs: Equatable {
    enum Kind: Hashable {
        case even, odd, a, b

        var isLetter: Bool { return self == .a || self == .b }
        var isFirst: Bool { return self == .even || self == .a }
    }

    /// Ce que le message dit de chaque semaine, dans l'ordre.
    var parts: [(kind: Kind, text: String)] = []
    var until: Date? = nil

    var isLettered: Bool { return parts.contains { $0.kind.isLetter } }

    static func == (one: PlanningPairs, two: PlanningPairs) -> Bool {
        return one.until == two.until && one.parts.map { $0.kind } == two.parts.map { $0.kind } && one.parts.map { $0.text } == two.parts.map { $0.text }
    }

    // « Semaine à midi » n'est pas une semaine A : la lettre est en majuscule, ou suivie de deux points.
    private static let heading: NSRegularExpression? = try? NSRegularExpression(
        pattern: "\\b(?:(?i:(?:en|les|la|une)\\s+)?(?i:sem(?:aines?|\\.)?)\\s+)(?:((?i:paires?|impaires?))|([ABab](?=\\s*[:=])|[AB]\\b(?!['’])))\\s*[:=–-]?")

    static func find(_ text: String, now: Date, calendar: Calendar) -> PlanningPairs? {
        guard let heading = heading, !text.contains("?") else { return nil }
        let limit: (until: Date?, rest: String) = PlanningEvery.end(in: text, now: now, calendar: calendar)
        var result: PlanningPairs = PlanningPairs(until: limit.until)
        var open: Kind? = nil
        func add(_ piece: String, _ kind: Kind) {
            let kept: String = piece.trimmingCharacters(in: CharacterSet(charactersIn: " \t,;()-–"))
            guard kept.contains(where: { $0.isNumber }) else { return }
            // Les lignes d'une même semaine se lisent ensemble : les prénoms se voient d'une ligne à l'autre.
            if let last = result.parts.last, last.kind == kind {
                result.parts[result.parts.count - 1].text = last.text + "\n" + kept
            } else {
                result.parts.append((kind, kept))
            }
        }
        for line in limit.rest.split(whereSeparator: \.isNewline).map({ String($0) }) {
            let found: [(range: Range<String.Index>, kind: Kind)] = heading.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { (match: NSTextCheckingResult) -> (range: Range<String.Index>, kind: Kind)? in
                guard let range = Range(match.range, in: line) else { return nil }
                if let word = Range(match.range(at: 1), in: line) { return (range, line[word].lowercased().hasPrefix("p") ? .even : .odd) }
                guard let letter = Range(match.range(at: 2), in: line) else { return nil }
                return (range, line[letter].lowercased() == "a" ? .a : .b)
            }
            guard let first = found.first else {
                if let kind = open { add(line, kind) }
                continue
            }
            let lead: String = String(line[..<first.range.lowerBound])
            let tail: String = String(line[first.range.upperBound...])
            // « Lundi 9h-17h (semaine paire) » : la semaine est dite après les heures.
            if found.count == 1, lead.contains(where: { $0.isNumber }), !tail.contains(where: { $0.isNumber }) {
                add(lead, first.kind)
                continue
            }
            for (index, one) in found.enumerated() {
                let end: String.Index = index + 1 < found.count ? found[index + 1].range.lowerBound : line.endIndex
                add(String(line[one.range.upperBound..<end]), one.kind)
            }
            open = found.last?.kind
        }
        let kinds: Set<Kind> = Set(result.parts.map { $0.kind })
        // Une lettre toute seule peut titrer un message ordinaire ; « semaine paire » suffit.
        if kinds.isEmpty || Set(kinds.map { $0.isLetter }).count > 1 || (result.isLettered && kinds.count < 2) { return nil }
        return result
    }

    /// Lundis où cette partie s'applique. `flips` : la semaine en cours est la B.
    func weeks(_ kind: Kind, flips: Bool, now: Date, calendar: Calendar) -> [Date] {
        var iso: Calendar = Calendar(identifier: .iso8601)
        iso.timeZone = calendar.timeZone
        let current: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        let count: Int = until == nil ? PlanningEvery.defaultWeeks : PlanningEvery.maxWeeks
        return (0..<count).map { PlanningRules.shiftWeek(current, by: $0, calendar: calendar) }.enumerated().filter { (index: Int, monday: Date) -> Bool in
            if let until = until, monday > until { return false }
            if kind.isLetter { return (index % 2 == 0) == (kind.isFirst != flips) }
            return (iso.component(.weekOfYear, from: monday) % 2 == 0) == kind.isFirst
        }.map { $0.element }
    }
}
