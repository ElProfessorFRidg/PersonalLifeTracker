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
    /// « Sauf le 23 » : ces dates-là ne sont pas prises.
    var skipped: Set<Date> = []
    /// Le message sans la répétition ni la date de fin.
    let rest: String

    /// Sans date de fin : quatre semaines, à vérifier avant d'enregistrer.
    static let defaultWeeks: Int = 4
    static let maxWeeks: Int = 26

    private static let day: String = "(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)s?"
    private static let months: String = "(janvier|fevrier|mars|avril|mai|juin|juillet|aout|septembre|octobre|novembre|decembre)"

    static func find(_ text: String, now: Date, calendar: Calendar) -> PlanningEvery? {
        // « Les mardis et jeudis 18h-22h » : au pluriel, c'est chaque semaine.
        let line: String = everySecond(DonneesText.fold(text)).replacingOccurrences(of: "(?<!tous )(?<!sauf )(?<!pas )(?<!sur )\\bles\\s+(?=(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)s\\b)", with: "tous les ", options: .regularExpression)
        // « Un samedi sur deux » : tous les samedis, en sautant une semaine.
        let alternate: String = "\\b(?:un|1)\\s+(\(day))\\s+sur\\s+(?:deux|2)\\b"
        let isAlternate: Bool = line.range(of: alternate, options: .regularExpression) != nil
        let folded: String = isAlternate ? line.replacingOccurrences(of: alternate, with: "tous les $1", options: .regularExpression) : line
        guard let every = folded.range(of: "\\b(?:tous les|chaque)\\s+(?=\(day)\\b)", options: .regularExpression) else { return untilDate(text, now: now, calendar: calendar) }
        var days: Set<Int> = []
        // « Et ce dimanche 9h-13h » n'est pas répété.
        for word in DonneesText.words(String(folded[every.upperBound...])).prefix(while: { $0 != "ce" }) {
            let single: String = word.hasSuffix("s") ? String(word.dropLast()) : word
            if let index = ScheduleTextParser.weekday(ofWord: single) { days.insert(index) }
        }
        if days.isEmpty { return nil }
        let plain: String = folded.replacingOccurrences(of: "\\b(?:tous les|chaque)\\s+(?=\(day)\\b)", with: "", options: .regularExpression)
        let except: (days: Set<Date>, rest: String) = PlanningEvery.exceptions(plain, now: now, calendar: calendar)
        let limit: (from: Date?, until: Date?, rest: String) = PlanningEvery.limits(except.rest, now: now, calendar: calendar)
        return PlanningEvery(days: days, from: limit.from, until: limit.until, step: isAlternate ? 2 : 1, skipped: except.days, rest: limit.rest)
    }

    /// « Lundi et mardi 9h-13h jusqu'au 5 février » : la date de fin suffit à dire que ça revient chaque semaine.
    private static func untilDate(_ text: String, now: Date, calendar: Calendar) -> PlanningEvery? {
        let folded: String = DonneesText.fold(text)
        let limit: (until: Date?, rest: String) = end(in: text, now: now, calendar: calendar)
        guard let until = limit.until, let far = calendar.date(byAdding: .day, value: 7, to: now), until > far,
              folded.range(of: "jusqu['’ ][^\\n]*?(?:\\d|\(months)|noel|mois)\\s*(?:\(months))?[\\s.!)]*(?:\\n|$)", options: .regularExpression) != nil,
              folded.range(of: "\\b\(day)\\b|\\btous les jours\\b", options: .regularExpression) != nil,
              // Des dates écrites disent déjà quels jours ; un congé a sa propre fin.
              DonneesText.fold(limit.rest).range(of: "\\d\\s?/\\s?\\d{1,2}(?!\\s?h)|\(day)\\s+\\d{1,2}(?!\\s?[h:\\d–-])|\\d\\s+\(months)|\\b(?:conges?|vacances|absente?|arret|dispo|cours|ferme)\\b", options: .regularExpression) == nil else { return nil }
        return PlanningEvery(days: Set(0...6), until: until, rest: limit.rest)
    }

    /// « Jusqu'au 30 juin » : la dernière date écrite, et le texte sans elle.
    static func end(in text: String, now: Date, calendar: Calendar) -> (until: Date?, rest: String) {
        guard let range = text.range(of: "jusqu['’ ]", options: [.regularExpression, .caseInsensitive]) else { return (nil, text) }
        let line: Range<String.Index> = text.lineRange(for: range)
        let found: (from: Date?, until: Date?, rest: String) = limits(DonneesText.fold(String(text[line])), now: now, calendar: calendar)
        return found.until == nil ? (nil, text) : (found.until, text.replacingCharacters(in: line, with: found.rest + "\n"))
    }

    private static func limits(_ text: String, now: Date, calendar: Calendar) -> (from: Date?, until: Date?, rest: String) {
        var rest: String = text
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
        return (from, until, rest)
    }

    /// « Sauf le 23 et le 30 », « sauf samedi 23 janvier ». Jamais une heure : « sauf 9h-12h ».
    private static func exceptions(_ text: String, now: Date, calendar: Calendar) -> (days: Set<Date>, rest: String) {
        let one: String = "(?:le\\s+)?(?:\(day)\\s+)?(\\d{1,2})(?:er)?(?!\\s?[h:]|\\d)(?:\\s?/\\s?(\\d{1,2})|\\s+\(months))?"
        let list: String = "\\bsauf\\s+\(one)(?:\\s*(?:,|et)\\s*\(one))*"
        guard let range = text.range(of: list, options: .regularExpression) else { return ([], text) }
        var days: Set<Date> = []
        for m in DonneesText.matches(one, in: String(text[range])) {
            let number: Int = Int(m[1]) ?? 0
            let today: Date = calendar.startOfDay(for: now)
            if let month = Int(m[2]) ?? DonneesText.months.firstIndex(where: { DonneesText.fold($0) == m[3] }).map({ $0 + 1 }) {
                if let date = next(day: number, month: month, now: now, calendar: calendar) { days.insert(date) }
            } else if let date = (0..<62).lazy.compactMap({ calendar.date(byAdding: .day, value: $0, to: today) }).first(where: { calendar.component(.day, from: $0) == number }) {
                days.insert(date)
            }
        }
        return (days, text.replacingCharacters(in: range, with: " "))
    }

    /// « 1 semaine sur 2 le samedi », « le samedi une semaine sur deux » : « un samedi sur deux ».
    private static func everySecond(_ text: String) -> String {
        let half: String = "\\b(?:une?|1)\\s+(?:semaine|sem\\.?)\\s+(?:sur|/)\\s*(?:deux|2)\\b"
        guard text.range(of: half, options: .regularExpression) != nil else { return text }
        let plain: String = text.replacingOccurrences(of: half, with: " ", options: .regularExpression)
        return plain.replacingOccurrences(of: "(?:\\b(?:les?|chaque|tous les)\\s+)?\\b((?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche))s?\\b", with: "un $1 sur deux", options: .regularExpression)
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
            if date >= max(today, from ?? today) && !skipped.contains(date) { result.append(date) }
            guard let following = calendar.date(byAdding: .day, value: 7 * step, to: date) else { break }
            date = following
        }
        return result
    }
}
