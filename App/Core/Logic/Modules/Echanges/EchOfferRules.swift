import Foundation

/// Ce qu'on a compris d'un message du type « tu peux venir demain 14h-19h ? ». À valider par l'utilisateur.
struct EchOffer: Equatable {
    var day: Date?
    var startMinutes: Int?
    var endMinutes: Int?
}

enum EchOfferParser {
    private static let range: String = #"(\d{1,2})\s*(?:h|:)\s*(\d{2})?\s*(?:-|–|—|à|a|/|jusqu'à)\s*(\d{1,2})\s*(?:h|:)?\s*(\d{2})?|\b(\d{1,2})\s*(?:-|–)\s*(\d{1,2})\b"#
    private static let dated: String = #"\b(\d{1,2})/(\d{1,2})\b"#

    private static func groups(_ text: String, _ pattern: String) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).map { (i: Int) -> String? in
            return Range(match.range(at: i), in: text).map { String(text[$0]) }
        }
    }

    /// Le lecteur des plannings envoyés par message d'abord : conversations copiées, abréviations, fautes. Sinon le jour et les heures séparément.
    static func read(_ text: String, now: Date, calendar: Calendar) -> EchOffer {
        let known: PlanningMessageParser.Result = PlanningMessageParser.read(text, week: now, calendar: calendar, now: now, guessesWeek: true)
        let today: Date = calendar.startOfDay(for: now)
        if let entry = known.entries.first(where: { $0.day >= today }), let range = entry.ranges.first {
            return EchOffer(day: entry.day, startMinutes: range.startMinutes, endMinutes: range.endMinutes)
        }
        return simple(text, now: now, calendar: calendar)
    }

    private static func simple(_ text: String, now: Date, calendar: Calendar) -> EchOffer {
        let lower: String = text.lowercased().replacingOccurrences(of: "’", with: "'")
        let day: Date? = readDay(lower, now: now, calendar: calendar)
        // La date « 17/11 » ne doit pas être lue comme une plage horaire.
        let hours: String = lower.replacingOccurrences(of: dated, with: " ", options: .regularExpression)
        var offer: EchOffer = EchOffer(day: day)
        guard let g = groups(hours, range), g.count == 6 else { return offer }
        let fromHour: Int? = Int(g[0] ?? g[4] ?? "")
        let toHour: Int? = Int(g[2] ?? g[5] ?? "")
        let fromMinute: Int = Int(g[1] ?? "") ?? 0
        let toMinute: Int = Int(g[3] ?? "") ?? 0
        guard let a = fromHour, let b = toHour, a < 24, b <= 24, fromMinute < 60, toMinute < 60 else { return offer }
        let start: Int = a * 60 + fromMinute
        var end: Int = b * 60 + toMinute
        if end == start { return offer }
        // « 6-2 » est ambigu : sans « h », une fin avant le début n'est pas devinée.
        if end < start {
            if g[4] != nil { return offer }
            end += 1440
        }
        offer.startMinutes = start
        offer.endMinutes = end
        return offer
    }

    private static func readDay(_ text: String, now: Date, calendar: Calendar) -> Date? {
        let today: Date = calendar.startOfDay(for: now)
        func plus(_ n: Int) -> Date? { return calendar.date(byAdding: .day, value: n, to: today) }
        if text.contains("après-demain") || text.contains("apres-demain") || text.contains("après demain") || text.contains("apres demain") { return plus(2) }
        if text.contains("demain") { return plus(1) }
        if text.contains("aujourd'hui") || text.contains("ce soir") || text.contains("cet aprem") { return today }
        if let g = groups(text, dated), g.count == 2, let d = Int(g[0] ?? ""), let m = Int(g[1] ?? "") {
            let year: Int = calendar.component(.year, from: today)
            for y in [year, year + 1] {
                if let date = calendar.date(from: DateComponents(year: y, month: m, day: d)),
                   calendar.component(.day, from: date) == d, calendar.component(.month, from: date) == m, date >= today {
                    return date
                }
            }
            return nil
        }
        let names: [String] = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
        let todayIndex: Int = HorBlockedRules.weekdayIndex(today, calendar: calendar)
        for (index, name) in names.enumerated() where text.contains(name) {
            let ahead: Int = (index - todayIndex + 7) % 7
            return plus(ahead == 0 ? 7 : ahead)
        }
        return nil
    }

    static func accept(day: String, hours: String) -> String { return "Oui, je peux venir \(day) \(hours). À bientôt !" }
    static func refuse(day: String) -> String { return "Je ne peux pas \(day), une prochaine fois ! Bonne journée !" }
    static func counter(day: String, fromMinutes: Int) -> String {
        return "\(day.prefix(1).uppercased())\(day.dropFirst()), je peux à partir de \(Formatting.clock(minutesFromMidnight: fromMinutes % 1440)). Ça te va ?"
    }
}
