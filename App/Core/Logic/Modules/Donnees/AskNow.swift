import Foundation

/// En plein service que rien n'a pointé, et l'argent de ce soir : le planning répond, sans attendre une session. Pur.
struct AskNow {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar
    let money: (Double) -> String

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String, _ moduleID: String = "") -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID)
    }

    private static let planning: String = "D'après ton planning dans l'app."

    func answer() -> AskAnswer? {
        if let pay = momentPay() { return pay }
        if let time = inMinutes() { return time }
        guard let shift = facts.unclocked(at: now, calendar: calendar), shift.activity == .work else { return nil }
        if let time = during(shift) { return time }
        return soFar(shift)
    }

    /// « Je finis dans une demi-heure » : l'heure que ça fera.
    private func inMinutes() -> AskAnswer? {
        guard says("je quitte dans", "je finis dans", "je termine dans", "je commence dans"), !words.contains("combien"), !words.contains("quand") else { return nil }
        let minutes: Int
        if says("demi heure") { minutes = 30 } else if says("une heure et demie") { minutes = 90 } else if says("dans une heure") { minutes = 60 } else {
            guard let found = DonneesText.matches("dans (\\d{1,3}) ?(min|mn|minutes?|h|heures?)\\b", in: folded).first, found.count > 2, let count = Int(found[1]) else { return nil }
            minutes = found[2].hasPrefix("h") ? count * 60 : count
        }
        guard (1...720).contains(minutes), let date = calendar.date(byAdding: .minute, value: minutes, to: now) else { return nil }
        return AskAnswer(text: "Ça fera \(Formatting.clock(date, calendar: calendar)).", basis: nil, understood: true)
    }

    /// « Combien je gagne ce soir ? » : le service de ce soir, pas le mois.
    private func momentPay() -> AskAnswer? {
        guard words.contains("combien"), has("gagn", "rapport", "touch"), !words.contains("ai"), !has("si", "sup") else { return nil }
        let moments: [(name: String, from: Int, to: Int)] = [("ce soir", 18, 30), ("ce matin", 0, 12), ("cet aprem", 12, 18), ("cet apres midi", 12, 18)]
        let moment: (name: String, from: Int, to: Int)? = moments.first(where: { says($0.name) })
        let isToday: Bool = says("aujourd hui")
        // « Cette nuit » : `AskNight` sait où elle en est.
        guard moment != nil || isToday else { return nil }
        let midnight: Date = calendar.startOfDay(for: now)
        let today: [ShiftFact] = facts.shifts.filter { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: now) }
        // Des heures déjà notées aujourd'hui : le calcul habituel, d'après elles.
        if facts.sessions.contains(where: { $0.activity == .work && $0.start >= midnight }) { return nil }
        let found: [ShiftFact] = today.filter { (shift: ShiftFact) -> Bool in
            guard let part = moment, let from = calendar.date(byAdding: .hour, value: part.from, to: midnight),
                  let to = calendar.date(byAdding: .hour, value: part.to, to: midnight) else { return true }
            return shift.start < to && shift.end > from
        }
        let label: String = moment.map { $0.name == "cet apres midi" ? "cet après-midi" : $0.name } ?? "aujourd'hui"
        guard let first = found.first else { return moment == nil ? nil : reply("Rien de prévu en taf \(label).", AskNow.planning) }
        guard let contract = facts.contract(on: first.start, placeID: first.placeID, employerID: first.employerID, calendar: calendar),
              let rate = facts.hourlyGross(on: first.start, contract: contract) else { return nil }
        let minutes: Int = found.reduce(0) { $0 + $1.minutes }
        return reply("Environ \(money(rate * Double(minutes) / 60)) brut \(label), pour \(Formatting.duration(minutes: minutes)).",
                     "\(AskNow.planning) Sans majoration ni prime.", "live_earnings")
    }

    /// « Je commence à quelle heure ? », « je bosse quand ? » pendant le service : c'est maintenant.
    private func during(_ shift: ShiftFact) -> AskAnswer? {
        let isElsewhere: Bool = has("demain", "prochain", "semaine", "mois", "apres", "week") || DonneesText.weekdays.contains(where: { words.contains($0) })
        if isElsewhere || words.contains("ai") { return nil }
        let asksStart: Bool = has("commenc", "embauch") && (says("quelle heure") || words.contains("quand"))
        let asksWhen: Bool = ["je bosse quand", "quand je bosse", "quand est ce que je bosse", "je travaille quand", "quand je travaille", "je taffe quand"].contains(folded)
        let asksHere: Bool = says("suis au taf", "suis au travail", "suis au boulot", "suis en service", "bosse la", "bosse en ce moment", "taf en ce moment")
        if asksStart || asksWhen || asksHere {
            return reply("T'es dessus : \(Formatting.clock(shift.start, calendar: calendar)) à \(Formatting.clock(shift.end, calendar: calendar)).", AskNow.planning, "end_of_day_countdown")
        }
        if folded == "je pars quand" || words.contains("pars") && says("dans combien") {
            let left: Int = max(1, Int((shift.end.timeIntervalSince(now) / 60).rounded(.up)))
            return reply("Dans \(Formatting.duration(minutes: left)), à \(Formatting.clock(shift.end, calendar: calendar)).", AskNow.planning, "end_of_day_countdown")
        }
        return nil
    }

    /// « J'ai bossé combien aujourd'hui ? » : depuis le début du créneau, tant que rien n'est noté.
    private func soFar(_ shift: ShiftFact) -> AskAnswer? {
        guard words.contains("combien"), words.contains("ai"), says("aujourd hui", "ce soir", "ce matin"), has("boss", "travaill", "heure", "taff", "gagn", "fait") else { return nil }
        if facts.sessions.contains(where: { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: now) }) { return nil }
        let minutes: Int = Int(now.timeIntervalSince(shift.start) / 60)
        let since: String = "depuis \(Formatting.clock(shift.start, calendar: calendar))"
        if has("gagn") {
            guard let contract = facts.contract(on: shift.start, placeID: shift.placeID, employerID: shift.employerID, calendar: calendar),
                  let rate = facts.hourlyGross(on: shift.start, contract: contract) else { return nil }
            return reply("Environ \(money(rate * Double(minutes) / 60)) brut \(since).", "\(AskNow.planning) Pas encore noté.", "live_earnings")
        }
        return reply("\(Formatting.duration(minutes: minutes)) \(since).", "\(AskNow.planning) Pas encore noté.", "end_of_day_countdown")
    }
}
