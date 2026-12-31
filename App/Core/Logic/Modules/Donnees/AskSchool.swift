import Foundation

/// « C'est quand Parcoursup ? », « il me faut combien pour la mention bien ? », « le bac c'est quand ? »
struct AskSchool {
    let words: [String]
    let grades: BacGrades?
    let exam: ExamPeriod?
    let now: Date
    let calendar: Calendar

    func answer() -> AskAnswer? {
        if DonneesText.hasStem(words, ["parcoursup", "voeu", "vœu"]) { return parcoursup() }
        let namesBac: Bool = words.contains("bac") || DonneesText.hasStem(words, ["mention"])
        let asksWhen: Bool = DonneesText.hasStem(words, ["quand", "jour", "date"]) || (" " + words.joined(separator: " ") + " ").contains(" combien de temps ") || (" " + words.joined(separator: " ") + " ").contains(" dans combien ")
        if namesBac, !asksWhen, DonneesText.hasStem(words, ["combien", "faut", "moyenne", "note", "mention"]) { return grade() }
        // S'inscrire au bac n'est pas la première épreuve.
        if asksWhen, namesBac, DonneesText.hasStem(words, ["inscri"]) { return AskAnswer(text: "C'est ton lycée qui donne la date. Demande à la vie scolaire.", basis: nil, understood: true, moduleID: "") }
        if asksWhen, namesBac || DonneesText.hasStem(words, ["exam", "epreuve", "brevet", "cap"]) { return date() }
        return nil
    }

    private func inDays(_ date: Date) -> String {
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        return days <= 0 ? "aujourd'hui" : (days == 1 ? "demain" : "dans \(days) jours")
    }

    private func parcoursup() -> AskAnswer {
        let ahead: [ParcoursupStep] = Parcoursup.steps(calendar: calendar).filter { $0.date > now }
        let wanted: String? = DonneesText.hasStem(words, ["confirm"]) ? "confirm"
            : (DonneesText.hasStem(words, ["reponse"]) ? "answers" : (DonneesText.hasStem(words, ["voeu", "vœu", "limite"]) ? "wishes" : nil))
        guard let step = ahead.first(where: { $0.id == wanted }) ?? ahead.first else {
            return AskAnswer(text: "Parcoursup 2027 est terminé.", basis: nil, understood: true)
        }
        return AskAnswer(text: "\(step.title) : \(DonneesText.day(step.date, calendar: calendar)), \(inDays(step.date)).", basis: "Calendrier officiel, à vérifier.", understood: true)
    }

    private var target: Int? {
        if DonneesText.hasStem(words, ["felicitation"]) { return 1800 }
        guard let index = words.firstIndex(of: "bien") else { return nil }
        let before: String = index > 0 ? words[index - 1] : ""
        return before == "tres" ? 1600 : (before == "assez" ? 1200 : 1400)
    }

    private func grade() -> AskAnswer {
        guard let grades = grades, !grades.notes.isEmpty else {
            return AskAnswer(text: "Tape tes notes dans « Ma note au bac » et je te réponds.", basis: nil, understood: true)
        }
        let goal: Int = target ?? grades.target
        let result: BacRules.Result = BacRules.result(BacRules.lines(grades, track: grades.track ?? .general), notes: grades.notes, target: goal)
        let average: String = BacRules.text(result.average ?? 0)
        let aim: String = "\(BacRules.text(goal)) au bac"
        let text: String
        if result.isComplete {
            text = "\(average) au bac : \(BacRules.mention(result.average ?? 0).lowercased())."
        } else if result.isSecured {
            text = "\(aim), c'est déjà assuré."
        } else if result.isOutOfReach {
            text = "\(aim), ce n'est plus possible. Ta moyenne est à \(average)."
        } else {
            text = "Il te faut \(BacRules.text(result.needed ?? goal)) sur le reste pour avoir \(aim). Ta moyenne est à \(average)."
        }
        return AskAnswer(text: text, basis: "Sur \(DonneesText.plural(result.known, "note", "notes")) et les coefficients 2027.", understood: true)
    }

    private func date() -> AskAnswer? {
        let named: OfficialExam? = OfficialExams.upcoming(now: now, calendar: calendar).first { (one: OfficialExam) -> Bool in
            words.contains(one.id) || (one.id == "general" && words.contains("bac"))
        }
        guard let period = exam ?? named.flatMap({ OfficialExams.period($0, calendar: calendar) }) else { return nil }
        guard let next = period.exams.filter({ $0.start > now }).min(by: { $0.start < $1.start }) else {
            guard period.startDay > now else { return nil }
            return AskAnswer(text: "\(period.title) commence \(DonneesText.day(period.startDay, calendar: calendar)), \(inDays(period.startDay)).", basis: nil, understood: true)
        }
        let isOfficial: Bool = OfficialExams.isOfficial(period)
        return AskAnswer(text: "\(next.title) : \(DonneesText.day(next.start, calendar: calendar)) à \(Formatting.clock(next.start, calendar: calendar)), \(inDays(next.start)).",
                         basis: isOfficial ? "Dates officielles, à vérifier sur ta convocation." : nil, understood: true)
    }
}
