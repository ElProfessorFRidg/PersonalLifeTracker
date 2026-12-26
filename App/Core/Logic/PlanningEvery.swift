import Foundation

/// « Tous les samedis 10h-18h jusqu'à Noël » : le créneau lu revient chaque semaine. Pur.
struct PlanningEvery: Equatable {
    /// Jours répétés, 0 = lundi.
    let days: Set<Int>
    /// « Tous les samedis de février » : pas avant le 1er.
    var from: Date? = nil
    /// Dernier jour écrit, nil si le message n'en donne pas.
    let until: Date?
    /// 2 : une semaine sur deux.
    var step: Int = 1
    /// Le message sans la répétition ni la date de fin.
    let rest: String

    /// Sans date de fin : quatre semaines, à vérifier avant d'enregistrer.
    static let defaultWeeks: Int = 4
    static let maxWeeks: Int = 26

    private static let day: String = "(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)s?"
    private static let months: String = "(janvier|fevrier|mars|avril|mai|juin|juillet|aout|septembre|octobre|novembre|decembre)"

    static func find(_ text: String, now: Date, calendar: Calendar) -> PlanningEvery? {
        // « Les mardis et jeudis 18h-22h » : au pluriel, c'est chaque semaine.
        let line: String = DonneesText.fold(text).replacingOccurrences(of: "(?<!tous )(?<!sauf )(?<!pas )(?<!sur )\\bles\\s+(?=(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)s\\b)", with: "tous les ", options: .regularExpression)
        // « Un samedi sur deux » : tous les samedis, en sautant une semaine.
        let alternate: String = "\\b(?:un|1)\\s+(\(day))\\s+sur\\s+(?:deux|2)\\b"
        let isAlternate: Bool = line.range(of: alternate, options: .regularExpression) != nil
        let folded: String = isAlternate ? line.replacingOccurrences(of: alternate, with: "tous les $1", options: .regularExpression) : line
        guard let every = folded.range(of: "\\b(?:tous les|chaque)\\s+(?=\(day)\\b)", options: .regularExpression) else { return nil }
        var days: Set<Int> = []
        // « Et ce dimanche 9h-13h » n'est pas répété.
        for word in DonneesText.words(String(folded[every.upperBound...])).prefix(while: { $0 != "ce" }) {
            let single: String = word.hasSuffix("s") ? String(word.dropLast()) : word
            if let index = ScheduleTextParser.weekday(ofWord: single) { days.insert(index) }
        }
        if days.isEmpty { return nil }
        var rest: String = folded.replacingOccurrences(of: "\\b(?:tous les|chaque)\\s+(?=\(day)\\b)", with: "", options: .regularExpression)
        var until: Date? = nil
        var from: Date? = nil
        let forms: [String] = ["jusqu'?\\s?au (\\d{1,2})(?:er)?\\s?/\\s?(\\d{1,2})\\b", "jusqu'?\\s?au (\\d{1,2})(?:er)? \(months)\\b",
                               "jusqu'?\\s?a (?:la )?fin (?:de |d')?\(months)\\b", "jusqu'?\\s?a noel\\b",
                               "jusqu'?\\s?en \(months)\\b", "\\b(?:de|d'|en|du mois de|du mois d'|au mois de) ?\(months)\\b", "\\bjusqu'?\\s?a la fin du mois\\b|\\b(?:du|ce) mois(?:[- ]ci)?\\b"]
        let plain: String = rest.replacingOccurrences(of: "’", with: "'")
        for (index, form) in forms.enumerated() {
            guard let range = plain.range(of: form, options: .regularExpression), let m = DonneesText.matches(form, in: plain).first else { continue }
            func number(ofMonth name: String) -> Int { return (DonneesText.months.firstIndex { DonneesText.fold($0) == name } ?? 0) + 1 }
            switch index {
            case 0: until = next(day: Int(m[1]) ?? 0, month: Int(m[2]) ?? 0, now: now, calendar: calendar)
            case 1: until = next(day: Int(m[1]) ?? 0, month: number(ofMonth: m[2]), now: now, calendar: calendar)
            case 2: until = next(day: 0, month: number(ofMonth: m[1]), now: now, calendar: calendar)
            case 4: until = next(day: 0, month: number(ofMonth: m[1]), now: now, calendar: calendar)
            case 5:
                until = next(day: 0, month: number(ofMonth: m[1]), now: now, calendar: calendar)
                from = until.flatMap { calendar.dateInterval(of: .month, for: $0)?.start }
            case 6: until = next(day: 0, month: calendar.component(.month, from: now), now: now, calendar: calendar)
            default: until = next(day: 25, month: 12, now: now, calendar: calendar)
            }
            rest = plain.replacingCharacters(in: range, with: " ")
            break
        }
        return PlanningEvery(days: days, from: from, until: until, step: isAlternate ? 2 : 1, rest: rest)
    }

    /// La prochaine fois que ce jour arrive. Jour 0 : dernier jour du mois.
    private static func next(day: Int, month: Int, now: Date, calendar: Calendar) -> Date? {
        guard (0...31).contains(day), (1...12).contains(month) else { return nil }
        let year: Int = calendar.component(.year, from: now)
        for y in [year, year + 1] {
            let parts: DateComponents = DateComponents(year: y, month: day == 0 ? month + 1 : month, day: day == 0 ? 0 : day)
            guard let date = calendar.date(from: parts) else { continue }
            // Le 31 avril n'existe pas : pas de date devinée.
            if day > 0 && calendar.component(.day, from: date) != day { return nil }
            if date >= calendar.startOfDay(for: now) { return date }
        }
        return nil
    }

    /// Les jours du créneau, une fois par semaine ou une semaine sur deux, à partir d'aujourd'hui.
    func dates(from first: Date, now: Date, calendar: Calendar) -> [Date] {
        guard days.contains(ScheduleTextParser.weekdayIndex(first, calendar)) else { return [first] }
        let today: Date = calendar.startOfDay(for: now)
        var result: [Date] = []
        var date: Date = calendar.startOfDay(for: first)
        while result.count < (until == nil ? Self.defaultWeeks : Self.maxWeeks) {
            if let until = until, date > until { break }
            if date >= max(today, from ?? today) { result.append(date) }
            guard let following = calendar.date(byAdding: .day, value: 7 * step, to: date) else { break }
            date = following
        }
        return result
    }
}
