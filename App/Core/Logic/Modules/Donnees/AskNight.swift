import Foundation

/// La nuit de taf en cours ou qui vient de finir : à 2 h du matin, « aujourd'hui » et « cette nuit » parlent d'elle. Pur.
struct AskNight {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar

    /// Commencée hier, en cours ou finie ce matin. Rien si un autre taf a commencé depuis.
    static func current(_ facts: AppFacts, now: Date, calendar: Calendar) -> SessionFact? {
        guard let last = facts.sessions.filter({ $0.activity == .work && $0.start <= now }).max(by: { $0.start < $1.start }) else { return nil }
        let end: Date = last.end ?? now
        guard now.timeIntervalSince(last.start) < 30 * 3600, !calendar.isDate(last.start, inSameDayAs: now), calendar.isDate(end, inSameDayAs: now) else { return nil }
        return end > calendar.startOfDay(for: now) ? last : nil
    }

    /// Les créneaux de taf d'aujourd'hui pas encore finis. Un service commencé hier soir qui court toujours passe avant.
    static func ahead(_ facts: AppFacts, now: Date, calendar: Calendar) -> [ShiftFact] {
        let open: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.end > now }
        let night: [ShiftFact] = open.filter { $0.start < calendar.startOfDay(for: now) }
        return night.isEmpty ? open.filter { calendar.isDate($0.start, inSameDayAs: now) } : night
    }

    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }

    func answer(money: (Double) -> String) -> AskAnswer? {
        let isNight: Bool = says("cette nuit", "la nuit derniere", "ma nuit")
        guard isNight || says("aujourd hui"), words.contains("combien"), !DonneesText.hasStem(words, ["cours", "reste", "vais", "prochain", "dorm", "pause", "depens"]),
              let night = AskNight.current(facts, now: now, calendar: calendar) else { return nil }
        var alone: AppFacts = facts
        alone.sessions = [night]
        let start: String = Formatting.clock(night.start, calendar: calendar)
        let when: String = night.end.map { "De \(start) à \(Formatting.clock($0, calendar: calendar))" } ?? "Depuis \(start)"
        if DonneesText.hasStem(words, ["gagn", "touch", "paye", "argent", "brut"]) {
            guard let gross = alone.grossEstimate(in: DateInterval(start: night.start, end: max(night.start, night.end ?? now)), now: now, calendar: calendar) else { return nil }
            return AskAnswer(text: "Environ \(money(gross)) brut cette nuit.", basis: "\(when). Estimation, sans majoration ni prime.", understood: true)
        }
        guard DonneesText.hasStem(words, ["fait", "boss", "travail", "heure", "taf"]) else { return nil }
        let minutes: Int = night.countedMinutes(base: facts.base, now: now, calendar: calendar)
        return AskAnswer(text: "\(Formatting.duration(minutes: minutes)) cette nuit\(night.isConfirmed ? "" : ", à confirmer").", basis: "\(when).", understood: true, moduleID: "day_replay")
    }
}
