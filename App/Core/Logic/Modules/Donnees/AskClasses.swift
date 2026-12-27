import Foundation

/// Questions sur les cours : le prochain, une matière, la salle, le programme d'un jour. Pur.
struct AskClasses {
    let words: [String]
    let classes: [ClassSlot]
    let facts: AppFacts
    var bigDays: [BigDay] = []
    let now: Date
    let calendar: Calendar

    /// Mots de question qui ressemblent au début d'une matière.
    private static let notSubjects: Set<String> = ["cours", "quand", "salle", "heure", "heures", "quel", "quelle", "quels", "quoi", "prochain", "prochaine", "demain",
                                                   "aujourd", "hui", "est", "mon", "mes", "les", "des", "pour", "dans", "avec", "matin", "soir", "aprem", "semaine",
                                                   "mois", "commence", "fini", "finis", "bosse", "taf", "boulot", "travail", "travaille", "planning"]

    private var upcoming: [ClassSlot] { return classes.filter { $0.end > now } }

    /// nil si la question ne parle pas de cours, ou pas d'un cours à venir.
    func answer() -> AskAnswer? {
        if words.contains("combien") || words.contains("etais") || words.contains("hier") || DonneesText.hasStem(words, ["dernier"]) { return nil }
        // « J'ai fait quoi le 24 ? » : un jour passé.
        if words.contains("ai"), words.contains("fait"), words.contains("quoi"), !words.contains("demain") { return nil }
        let asksRoom: Bool = words.contains("salle") || words.contains("salles")
        let named: [ClassSlot] = upcoming.filter { isNamed($0.subject) }
        let day: Date? = self.day
        if !named.isEmpty, asksRoom || words.contains("ou") || words.contains("quand") || words.contains("ai") || words.contains("prochain") || words.contains("heure") {
            let wanted: [ClassSlot] = day.map { (d: Date) in named.filter { calendar.isDate($0.start, inSameDayAs: d) } } ?? named
            guard let next = wanted.first else {
                return AskAnswer(text: "Pas de \(named[0].subject) \(day.map { DonneesText.day($0, calendar: calendar) } ?? "").", basis: "D'après ton emploi du temps.", understood: true)
            }
            return one(next, asksRoom: asksRoom)
        }
        if asksRoom {
            guard let next = upcoming.first(where: { $0.start > now || $0.room != nil }) else { return none }
            return one(next, asksRoom: true)
        }
        let text: String = " " + words.joined(separator: " ") + " "
        // « Emploi du temps de lundi », « quelles matières demain ».
        let asksTimetable: Bool = text.contains(" emploi du temps ") || text.contains(" edt ") || words.contains("matieres")
        let isAboutClasses: Bool = words.contains("cours") || asksTimetable
        if isAboutClasses, words.contains("prochain"), let next = upcoming.first(where: { $0.start > now }) { return one(next, asksRoom: false) }
        // Aucun emploi du temps : le dire, plutôt que « j'ai pas compris ».
        if classes.isEmpty, !facts.shifts.contains(where: { $0.activity == .education && $0.end > now }), words.contains("ai") || words.contains("prochain"), !DonneesText.hasStem(words, ["note", "interro", "controle", "devoir", "exam"]),
           isAboutClasses && words.contains("prochain") || (day != nil || words.contains("quand")) && words.contains(where: { $0.count >= 4 && Homeworks.subject($0, among: QuickWish.usualSubjects) != nil }) { return none }
        if let day = day, asksTimetable || words.contains("quoi") || (isAboutClasses && (words.contains("quels") || words.contains("programme"))) {
            return program(day, onlyClasses: isAboutClasses)
        }
        if day == nil, !isAboutClasses, asksForAll, let p = AskRules.period(words, now: now, calendar: calendar) ?? later { return program(p) }
        return nil
    }

    /// « J'ai quoi cette semaine ? », « quoi de prévu ce week-end ? », « mon programme ».
    private var asksForAll: Bool {
        let text: String = " " + words.joined(separator: " ") + " "
        return text.contains(" ai quoi ") || text.contains(" quoi de prevu ") || words.contains("programme")
    }

    /// Sans période : les sept prochains jours.
    private var later: AskPeriod? {
        let today: Date = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: 7, to: today).map { AskPeriod(interval: DateInterval(start: today, end: $0), label: "ces sept prochains jours") }
    }

    /// Une ligne par jour où il se passe quelque chose.
    private func program(_ p: AskPeriod) -> AskAnswer? {
        var day: Date = max(calendar.startOfDay(for: now), calendar.startOfDay(for: p.interval.start))
        var lines: [String] = []
        while day < p.interval.end, lines.count < 14 {
            let parts: [String] = summary(day)
            if !parts.isEmpty { lines.append("\(DonneesText.capitalized(DonneesText.day(day, calendar: calendar))) : \(parts.joined(separator: ", "))") }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        if p.interval.end <= now { return nil }
        return AskAnswer(text: lines.isEmpty ? "Rien de prévu \(p.label)." : lines.joined(separator: "\n"), basis: "D'après ton planning dans l'app.", understood: true)
    }

    /// Les cours d'un jour tiennent en une fois, du premier au dernier.
    private func summary(_ day: Date) -> [String] {
        var parts: [String] = bigDays.filter { calendar.isDate($0.date, inSameDayAs: day) }.map { $0.name }
        if facts.isDayOff(day, calendar: calendar) { parts.append("congé") }
        var timed: [(start: Date, text: String)] = facts.shifts.filter { $0.activity != .education && calendar.isDate($0.start, inSameDayAs: day) }
            .map { ($0.start, "\(AskContext.name($0)) de \(span($0.start, $0.end))") }
        let lessons: [ClassSlot] = classes.filter { calendar.isDate($0.start, inSameDayAs: day) }
        if let first = lessons.map({ $0.start }).min(), let last = lessons.map({ $0.end }).max() { timed.append((first, "cours de \(span(first, last))")) }
        return parts + timed.sorted { $0.start < $1.start }.map { $0.text }
    }

    private var none: AskAnswer { return AskAnswer(text: "J'ai aucun cours à venir.", basis: "Ajoute ton emploi du temps et je te réponds.", understood: true) }

    private var day: Date? {
        return AskContext.nextDay(words, now: now, calendar: calendar)
    }

    /// « maths » trouve « Mathématiques », « svt » trouve « SVT ».
    private func isNamed(_ subject: String) -> Bool {
        let parts: [String] = DonneesText.words(subject).filter { $0.count >= 3 && !Self.notSubjects.contains($0) }
        return words.contains { (word: String) -> Bool in
            guard word.count >= 3, !Self.notSubjects.contains(word), !DonneesText.weekdays.contains(word) else { return false }
            return parts.contains { word.count < 4 ? $0 == word : $0.hasPrefix(word.prefix(4)) && (word.count < 6 || $0.hasPrefix(word.prefix(6)) || word.hasSuffix("s")) }
        }
    }

    private func one(_ slot: ClassSlot, asksRoom: Bool) -> AskAnswer {
        let when: String = "\(DonneesText.day(slot.start, calendar: calendar)) de \(Formatting.clock(slot.start, calendar: calendar)) à \(Formatting.clock(slot.end, calendar: calendar))"
        if asksRoom {
            guard let room = slot.room else {
                return AskAnswer(text: "Je connais pas la salle de \(slot.subject), \(when).", basis: "Ajoute-la dans ton emploi du temps.", understood: true)
            }
            return AskAnswer(text: "\(room), pour \(slot.subject), \(when).", basis: "D'après ton emploi du temps.", understood: true)
        }
        let name: String = calendar.isDate(slot.start, inSameDayAs: now) && slot.start <= now ? "\(slot.title), en ce moment" : slot.title
        return AskAnswer(text: "\(name) : \(when).", basis: "D'après ton emploi du temps.", understood: true)
    }

    /// « J'ai quoi demain ? » : cours et taf, dans l'ordre.
    private func program(_ day: Date, onlyClasses: Bool) -> AskAnswer {
        var lines: [(start: Date, text: String)] = classes.filter { calendar.isDate($0.start, inSameDayAs: day) }.map { ($0.start, "\(span($0.start, $0.end)) : \($0.title)") }
        if !onlyClasses {
            lines += facts.shifts.filter { $0.activity != .education && calendar.isDate($0.start, inSameDayAs: day) }
                .map { ($0.start, "\(span($0.start, $0.end)) : \(DonneesText.capitalized(AskContext.name($0)))") }
            lines += bigDays.filter { calendar.isDate($0.date, inSameDayAs: day) }.map { (day, $0.name) }
        }
        let name: String = DonneesText.day(day, calendar: calendar)
        if lines.isEmpty { return AskAnswer(text: onlyClasses ? "Aucun cours \(name)." : "Rien de prévu \(name).", basis: "D'après ton planning dans l'app.", understood: true) }
        return AskAnswer(text: ([DonneesText.capitalized(name)] + lines.sorted { $0.start < $1.start }.map { $0.text }).joined(separator: "\n"),
                         basis: "D'après ton planning dans l'app.", understood: true)
    }

    private func span(_ start: Date, _ end: Date) -> String {
        return "\(Formatting.clock(start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar))"
    }
}
