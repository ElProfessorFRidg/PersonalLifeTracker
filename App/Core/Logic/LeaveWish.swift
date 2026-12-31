import Foundation

/// « congé du 10 au 15 février », « malade demain », « en vacances la semaine prochaine » : des dates et un type, à relire avant de poser. Pur.
struct LeaveWish: Equatable {
    let first: Date
    let last: Date
    let kind: LeaveKindChoice

    private static let names: Set<String> = ["conge", "conges", "vacances", "malade", "maladie", "arret", "grippe", "off", "cp", "rtt", "recup", "absent", "absente"]
    private static let illness: Set<String> = ["malade", "maladie", "arret", "grippe"]
    /// Un mot hors de cette liste, et la phrase parle d'autre chose.
    private static let fillers: Set<String> = ["je", "j", "ai", "suis", "serai", "sera", "etais", "ete", "un", "une", "de", "d", "du", "au", "aux", "a", "le", "la", "l", "les", "et", "en", "mon", "ma", "mes", "mis", "me", "c", "est",
                                               "jour", "jours", "jusqu", "jusque", "pour", "pose", "poser", "note", "noter", "ajoute", "ajouter", "mets", "prends", "pars", "paye", "payes", "sans", "solde", "travail",
                                               "semaine", "semaines", "cette", "ce", "prochain", "prochaine", "demain", "apres", "aujourd", "hui", "hier", "depuis", "pendant", "partir", "taf"]
    /// Au-delà, une faute de lecture est plus probable qu'un vrai congé.
    private static let longest: Int = 62

    /// Nil sans mot de congé, sans date, pour une question ou pour une phrase qui dit autre chose.
    static func read(_ text: String, now: Date, calendar: Calendar) -> LeaveWish? {
        if text.contains("?") { return nil }
        let said: [String] = wholeWeekEnd(DonneesText.words(text))
        // « Mon prochain dimanche off » : tu demandes lequel.
        if said.prefix(2) == ["mon", "prochain"] || said.prefix(2) == ["mes", "prochains"] { return nil }
        // « Mets-moi en repos vendredi » pose un jour. « Je suis en repos vendredi » le raconte.
        let isOrder: Bool = said.contains("repos") && ["mets", "met", "pose", "note"].contains(said.first ?? "")
        let words: [String] = said.filter { !(isOrder && ["repos", "moi"].contains($0)) }
        // « Je prends mon vendredi » : le jour est à toi, donc posé.
        let takes: Bool = said.contains("mon") && (said.prefix(2) == ["je", "prends"] || said.prefix(3) == ["j", "ai", "pris"])
        let poses: Bool = isOrder || takes || words.first == "pose" || words.prefix(2) == ["je", "pose"] || words.prefix(3) == ["j", "ai", "pose"]
        // « Je vais pas bosser demain, je suis malade », jamais « je suis pas malade ».
        let isSick: Bool = words.contains { illness.contains($0) } && DonneesText.matches(" pas (?:en )?(?:malade|arret) ", in: " " + words.joined(separator: " ") + " ").isEmpty
        let excuse: Set<String> = isSick ? ["pas", "vais", "viens", "viendrai", "venir", "bosse", "bosser", "travailler", "y", "aller", "irai"] : []
        guard poses || words.contains(where: { names.contains($0) }), words.allSatisfy({ isKnown($0) || excuse.contains($0) }) else { return nil }
        guard let dates = range(words, now: now, calendar: calendar) else { return nil }
        // « Samedi off » est un repos, il ne prend pas dans tes congés payés.
        let isOnlyOff: Bool = words.contains("off") && !words.contains { ["conge", "conges", "cp", "paye", "payes", "vacances"].contains($0) }
        let kind: LeaveKindChoice = words.contains(where: { illness.contains($0) }) ? .sick : (words.contains("solde") ? .unpaid : (isOrder || words.contains("rtt") || words.contains("recup") || words.contains("absent") || words.contains("absente") || isOnlyOff ? .other : .paid))
        let length: Int = calendar.dateComponents([.day], from: dates.first, to: dates.last).day ?? 0
        // « Je pars en vacances le 13 février » : il manque le retour, un seul jour serait faux.
        if length == 0, words.contains("pars") || words.contains("commencent"), words.contains("vacances") { return nil }
        guard length >= 0, length < longest else { return nil }
        return LeaveWish(first: dates.first, last: dates.last, kind: kind)
    }

    /// « Week-end off » : samedi et dimanche.
    private static func wholeWeekEnd(_ words: [String]) -> [String] {
        let text: String = words.joined(separator: " ")
        guard !words.contains(where: { DonneesText.weekdays.contains($0) || ["prochain", "deux", "tous", "chaque", "mon"].contains($0) }), let range = text.range(of: "\\b(?:tout )?(?:ce |le )?week ?end\\b", options: .regularExpression) else { return words }
        return DonneesText.words(text.replacingCharacters(in: range, with: "samedi et dimanche"))
    }

    private static func isKnown(_ word: String) -> Bool {
        return names.contains(word) || fillers.contains(word) || dayNumber(word) != nil || weekday(word) != nil || month(word) != nil
    }

    private static func dayNumber(_ word: String) -> Int? {
        let digits: String = word.hasSuffix("er") ? String(word.dropLast(2)) : word
        guard let day = Int(digits), (1...31).contains(day) else { return nil }
        return day
    }

    private static func weekday(_ word: String) -> Int? { return DonneesText.weekdays.firstIndex { $0 == word }.map { $0 + 1 } }
    private static func month(_ word: String) -> Int? { return DonneesText.months.firstIndex { DonneesText.fold($0) == word }.map { $0 + 1 } }

    // MARK: Les dates

    /// « 10 février », « lundi », « demain » : ce qu'un bout de phrase nomme.
    private struct Point {
        var day: Int? = nil
        var month: Int? = nil
        var weekday: Int? = nil
        /// Jours depuis aujourd'hui.
        var offset: Int? = nil

        init(_ words: [String]) {
            if words.contains("demain") { offset = words.contains("apres") ? 2 : 1 }
            if words.contains("aujourd") { offset = 0 }
            if words.contains("hier") { offset = -1 }
            weekday = words.lazy.compactMap { LeaveWish.weekday($0) }.first
            month = words.lazy.compactMap { LeaveWish.month($0) }.first
            for (index, word) in words.enumerated() {
                guard let number = LeaveWish.dayNumber(word) else { continue }
                // « 3 jours » est une durée, pas le 3.
                if index + 1 < words.count, words[index + 1].hasPrefix("jour") || words[index + 1].hasPrefix("semaine") { continue }
                day = number
                break
            }
        }

        var isEmpty: Bool { return day == nil && weekday == nil && offset == nil }

        func fits(_ date: Date, _ calendar: Calendar) -> Bool {
            let c: DateComponents = calendar.dateComponents([.day, .month, .weekday], from: date)
            if let day = day { return c.day == day && (month == nil || c.month == month) }
            return weekday == c.weekday
        }
    }

    /// Le premier jour qui convient, en avançant ou en reculant.
    private static func find(_ point: Point, from start: Date, step: Int, calendar: Calendar) -> Date? {
        for index in 0...366 {
            guard let date = calendar.date(byAdding: .day, value: index * step, to: start) else { return nil }
            if point.fits(date, calendar) { return calendar.startOfDay(for: date) }
        }
        return nil
    }

    private static func range(_ words: [String], now: Date, calendar: Calendar) -> (first: Date, last: Date)? {
        let today: Date = calendar.startOfDay(for: now)
        func day(_ offset: Int, from date: Date) -> Date { return calendar.date(byAdding: .day, value: offset, to: date) ?? date }
        func date(_ point: Point, from start: Date, step: Int) -> Date? {
            if let offset = point.offset { return day(offset, from: today) }
            return point.isEmpty ? nil : find(point, from: start, step: step, calendar: calendar)
        }
        let text: String = " " + words.joined(separator: " ") + " "
        let isPast: Bool = words.contains("etais") || words.contains("ete") || words.contains("hier")

        // « la semaine prochaine », « cette semaine » : du lundi au dimanche.
        if text.contains(" semaine prochaine ") || text.contains(" cette semaine ") {
            let week: DateInterval = FactPeriods.week(now, calendar: calendar, offset: text.contains(" semaine prochaine ") ? 1 : 0)
            return (max(today, week.start), day(-1, from: week.end))
        }
        // « Malade depuis lundi » : le lundi d'avant, jusqu'à aujourd'hui.
        if let index = words.firstIndex(of: "depuis"), !words.contains(where: { $0.hasPrefix("jusqu") }) {
            let after: [String] = Array(words[(index + 1)...])
            if after.count == 2, after[1].hasPrefix("jour"), let count = Int(after[0]) { return (day(-count, from: today), today) }
            guard let start = date(Point(after), from: today, step: -1), start <= today else { return nil }
            return (start, today)
        }
        // « jusqu'à vendredi » : à partir d'aujourd'hui.
        if let index = words.firstIndex(where: { $0.hasPrefix("jusqu") }) {
            let start: Point = Point(Array(words[..<index]))
            guard let last = date(Point(Array(words[(index + 1)...])), from: today, step: 1) else { return nil }
            let first: Date = date(start, from: last, step: -1) ?? today
            // « Congé lundi prochain jusqu'à vendredi », dit un mercredi : la semaine d'après.
            if first < today, !isPast, start.weekday != nil, start.day == nil, !words.contains(where: { illness.contains($0) }) { return (day(7, from: first), day(7, from: last)) }
            return (first, last)
        }
        // « du 10 au 15 février », « de lundi à mercredi » : la fin d'abord, le début juste avant.
        let links: [Int] = words.indices.filter { ["au", "a", "et"].contains(words[$0]) }
        for index in links {
            let left: Point = Point(Array(words[..<index]))
            let right: Point = Point(Array(words[(index + 1)...]))
            if left.isEmpty || right.isEmpty { continue }
            guard let last = date(right, from: today, step: isPast ? -1 : 1), let first = date(left, from: last, step: -1) else { return nil }
            // « et » joint deux jours qui se suivent, jamais un trou.
            if words[index] == "et", calendar.dateComponents([.day], from: first, to: last).day != 1 { return nil }
            // « du lundi au vendredi » dit un mercredi : la semaine d'après, sauf un arrêt déjà commencé.
            if first < today, !isPast, left.weekday != nil, left.day == nil, !words.contains(where: { illness.contains($0) }) { return (day(7, from: first), day(7, from: last)) }
            return (first, last)
        }
        // « 3 jours à partir de lundi », « malade 3 jours », « 2 semaines ».
        let point: Point = Point(words)
        let first: Date? = date(point, from: today, step: isPast ? -1 : 1)
        for (index, word) in words.enumerated() where index > 0 && (word.hasPrefix("jour") || word.hasPrefix("semaine")) {
            guard let count = Int(words[index - 1]) ?? (words[index - 1].hasPrefix("un") ? 1 : nil), count > 0 else { continue }
            let length: Int = word.hasPrefix("semaine") ? count * 7 : count
            // « un jour » sans date ne dit pas lequel.
            guard let start = first ?? (words.contains(where: { illness.contains($0) }) ? today : nil) else { return nil }
            return (start, day(length - 1, from: start))
        }
        return first.map { ($0, $0) }
    }

    /// « Congé payé, lundi 10 février », « Maladie, du 10 au 15 février ».
    func title(calendar: Calendar) -> String { return "\(kind.title), \(DonneesText.span(first, last, calendar: calendar))" }
}
