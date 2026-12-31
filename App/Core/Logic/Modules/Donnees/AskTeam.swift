import Foundation

/// Questions sur l'équipe : avec qui, qui bosse, qui peut remplacer, quand bosse un collègue. Pur.
struct AskTeam {
    let words: [String]
    let team: [EchMember]
    let facts: AppFacts
    let now: Date
    let calendar: Calendar

    private static let basis: String = "D'après les plannings importés."

    /// nil si la question ne parle pas de l'équipe.
    func answer() -> AskAnswer? {
        if let member = named, words.contains("quand") || words.contains("heure") || words.contains("bosse") || words.contains("travaille") || words.contains("horaires") {
            return schedule(member)
        }
        guard words.contains("qui") || words.contains("collegues") || words.contains("equipe") else { return nil }
        if team.isEmpty { return AskAnswer(text: "Je connais pas encore ton équipe.", basis: "Importe un planning d'équipe et je te réponds.", understood: true) }
        if DonneesText.hasStem(words, ["remplac", "echang", "libre", "dispo"]) { return free() }
        if words.contains("avec") { return company() }
        return DonneesText.hasStem(words, ["boss", "travail", "taf", "la"]) ? everyone(day ?? calendar.startOfDay(for: now)) : company()
    }

    private var named: EchMember? {
        return team.first { (m: EchMember) -> Bool in
            guard let first = DonneesText.words(m.name).first, first.count >= 3 else { return false }
            return words.contains(first)
        }
    }

    private var day: Date? {
        let today: Date = calendar.startOfDay(for: now)
        if words.contains("demain") { return calendar.date(byAdding: .day, value: words.contains("apres") ? 2 : 1, to: today) }
        if words.contains("aujourd") || words.contains("soir") || words.contains("aprem") { return today }
        return AskContext.namedDay(words, now: now, calendar: calendar, future: true) ?? DonneesText.weekdayDate(words, now: now, calendar: calendar, future: true)
    }

    private var shift: ShiftFact? {
        let upcoming: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.end > now }
        guard let day = day else { return upcoming.first }
        return upcoming.first { calendar.isDate($0.start, inSameDayAs: day) }
    }

    private func company() -> AskAnswer {
        guard let shift = shift else {
            let text: String = day.map { "Tu bosses pas \(DonneesText.day($0, calendar: calendar))." } ?? "T'as aucun créneau à venir."
            return AskAnswer(text: text, basis: Self.basis, understood: true)
        }
        let names: [String] = EchTeamRules.present(team, start: shift.start, end: shift.end)
        let when: String = "\(DonneesText.day(shift.start, calendar: calendar)), \(span(shift.start, shift.end))"
        return AskAnswer(text: names.isEmpty ? "Personne de connu avec toi \(when)." : "Avec \(names.joined(separator: ", ")), \(when).", basis: Self.basis, understood: true)
    }

    private func everyone(_ day: Date) -> AskAnswer {
        let lines: [(start: Date, text: String)] = team.flatMap { (m: EchMember) -> [(start: Date, text: String)] in
            m.slots.filter { calendar.isDate($0.start, inSameDayAs: day) }.map { ($0.start, "\(m.name) : \(span($0.start, $0.end))") }
        }
        let name: String = DonneesText.day(day, calendar: calendar)
        if lines.isEmpty { return AskAnswer(text: "Je vois personne \(name).", basis: Self.basis, understood: true) }
        return AskAnswer(text: ([DonneesText.capitalized(name)] + lines.sorted { ($0.start, $0.text) < ($1.start, $1.text) }.map { $0.text }).joined(separator: "\n"),
                         basis: Self.basis, understood: true)
    }

    private func free() -> AskAnswer {
        guard let wanted = day ?? shift?.start else { return AskAnswer(text: "T'as aucun créneau à venir.", basis: Self.basis, understood: true) }
        let names: [String] = EchTeamRules.free(team, on: wanted, calendar: calendar)
        let name: String = DonneesText.day(wanted, calendar: calendar)
        return AskAnswer(text: names.isEmpty ? "Je vois personne de libre \(name)." : "Pas prévus \(name) : \(names.joined(separator: ", ")).",
                         basis: "D'après le planning, à confirmer avec la personne.", understood: true)
    }

    private func schedule(_ member: EchMember) -> AskAnswer {
        let next: [EchTeamSlot] = EchTeamRules.upcoming(member, after: now)
            .filter { (s: EchTeamSlot) -> Bool in day.map { calendar.isDate(s.start, inSameDayAs: $0) } ?? true }
        if next.isEmpty {
            return AskAnswer(text: "Rien de connu pour \(member.name)\(day.map { " " + DonneesText.day($0, calendar: calendar) } ?? "").", basis: Self.basis, understood: true)
        }
        return AskAnswer(text: ([member.name] + next.map { "\(DonneesText.capitalized(DonneesText.day($0.start, calendar: calendar))), \(span($0.start, $0.end))" }).joined(separator: "\n"),
                         basis: Self.basis, understood: true)
    }

    private func span(_ start: Date, _ end: Date) -> String {
        return "\(Formatting.clock(start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar))"
    }
}
