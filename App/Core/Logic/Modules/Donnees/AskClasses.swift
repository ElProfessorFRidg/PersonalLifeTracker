import Foundation

/// Questions sur les cours : le prochain, une matière, la salle, le programme d'un jour. Pur.
struct AskClasses {
    let words: [String]
    let classes: [ClassSlot]
    let facts: AppFacts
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
        let isAboutClasses: Bool = words.contains("cours")
        if isAboutClasses, words.contains("prochain"), let next = upcoming.first(where: { $0.start > now }) { return one(next, asksRoom: false) }
        if let day = day, words.contains("quoi") || (isAboutClasses && (words.contains("quels") || words.contains("programme"))) {
            return program(day, onlyClasses: isAboutClasses)
        }
        return nil
    }

    private var none: AskAnswer { return AskAnswer(text: "J'ai aucun cours à venir.", basis: "Ajoute ton emploi du temps et je te réponds.", understood: true) }

    private var day: Date? {
        let today: Date = calendar.startOfDay(for: now)
        if words.contains("demain") { return calendar.date(byAdding: .day, value: words.contains("apres") ? 2 : 1, to: today) }
        if words.contains("aujourd") || words.contains("soir") || words.contains("aprem") { return today }
        return AskContext.namedDay(words, now: now, calendar: calendar, future: true) ?? DonneesText.weekdayDate(words, now: now, calendar: calendar, future: true)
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
            lines += facts.shifts.filter { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) }.map { ($0.start, "\(span($0.start, $0.end)) : Taf") }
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
