import Foundation

/// Ce soir et cette nuit : dormir, être libre, ce qu'il reste. Le service d'avant la nuit n'est pas « ta reprise ». Pur.
struct AskEvening {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar

    private static let planning: String = "D'après ton planning dans l'app."

    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func clock(_ date: Date) -> String { return Formatting.clock(date, calendar: calendar) }
    private func reply(_ text: String, _ basis: String? = AskEvening.planning, _ moduleID: String = "") -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID)
    }

    /// Les créneaux enchaînés n'en font qu'un.
    private var shifts: [ShiftFact] { return ShiftChain.merged(facts.shifts.filter { $0.activity == .work || $0.activity == .education }).sorted { $0.start < $1.start } }

    func answer() -> AskAnswer? {
        return night() ?? nap() ?? freeTonight() ?? leftTonight() ?? leftThisPeriod() ?? daysLeft() ?? clockedIn()
    }

    private func hour(_ hours: Int) -> Date { return calendar.date(byAdding: .hour, value: hours, to: calendar.startOfDay(for: now)) ?? now }

    /// « Je peux dormir combien cette nuit ? » : de la fin de ta soirée à ta reprise.
    private func night() -> AskAnswer? {
        guard has("dormi"), says("cette nuit", "ce soir"), words.contains("peux") || words.contains("peut") || words.contains("vais") else { return nil }
        // Avant 5 h, la nuit est déjà là.
        let isNight: Bool = calendar.component(.hour, from: now) < 5
        let bed: Date = isNight ? now : max(now, hour(20))
        let evening: Date = shifts.filter { $0.start < bed && $0.end > now }.map { $0.end }.max().map { max($0, bed) } ?? bed
        guard let next = shifts.first(where: { $0.start >= evening }) else { return reply("Rien de prévu après, dors tant que tu veux.") }
        let gap: Int = Int(next.start.timeIntervalSince(evening) / 60)
        if gap >= 16 * 60 { return reply("Dors tant que tu veux. Tu reprends \(DonneesText.day(next.start, calendar: calendar)) à \(clock(next.start)).") }
        return reply("\(Formatting.duration(minutes: gap)) entre \(clock(evening)) et ta reprise à \(clock(next.start)).", "Trajet et réveil à enlever.", "short_night")
    }

    /// « Je peux faire une sieste ? » : le temps avant le prochain créneau d'aujourd'hui.
    private func nap() -> AskAnswer? {
        guard words.contains("sieste"), !words.contains("hier"), !words.contains("ai") else { return nil }
        if let current = shifts.first(where: { $0.start <= now && $0.end > now }) { return reply("Tu bosses jusqu'à \(clock(current.end)).") }
        guard let next = shifts.first(where: { $0.start > now && calendar.isDate($0.start, inSameDayAs: now) }) else { return reply("Vas-y, plus rien aujourd'hui.") }
        let left: Int = Int(next.start.timeIntervalSince(now) / 60)
        return reply(left < 60 ? "Un peu court : tu reprends à \(clock(next.start))." : "Oui, tu reprends à \(clock(next.start)), dans \(Formatting.duration(minutes: left)).")
    }

    /// « Je suis libre à partir de quelle heure ce soir ? »
    private func freeTonight() -> AskAnswer? {
        guard words.contains("libre") || has("dispo"), says("ce soir"), says("quelle heure") || words.contains("quand") else { return nil }
        guard let last = shifts.last(where: { calendar.isDate($0.start, inSameDayAs: now) && $0.end > now }) else { return reply("Dès maintenant, plus rien aujourd'hui.") }
        if last.start >= hour(20) { return reply("Jusqu'à \(clock(last.start)), puis tu bosses.") }
        return reply("À partir de \(clock(last.end)).")
    }

    /// « Combien de temps il me reste ce soir ? »
    private func leftTonight() -> AskAnswer? {
        guard words.contains("reste"), says("ce soir"), words.contains("combien"), !has("argent", "euro", "sous", "cour", "devoir"), facts.running == nil else { return nil }
        guard let tonight = shifts.first(where: { calendar.isDate($0.start, inSameDayAs: now) && $0.end > now }) else { return reply("Plus rien ce soir.") }
        if tonight.start > now { return reply("\(Formatting.duration(minutes: tonight.minutes)), de \(clock(tonight.start)) à \(clock(tonight.end)).") }
        return reply("\(Formatting.duration(minutes: max(1, Int((tonight.end.timeIntervalSince(now) / 60).rounded(.up))))), jusqu'à \(clock(tonight.end)).", AskEvening.planning, "end_of_day_countdown")
    }

    /// « Il me reste combien d'heures avant la fin du mois ? » : le planning, pas l'heure de fin du jour.
    private func leftThisPeriod() -> AskAnswer? {
        guard words.contains("combien"), has("heure", "bosser", "travailler", "taffer"), says("avant la fin", "jusqu a la fin"), !has("contrat", "argent", "euro") else { return nil }
        let isWeek: Bool = words.contains("semaine")
        guard isWeek || words.contains("mois") else { return nil }
        let end: Date = (isWeek ? FactPeriods.week(now, calendar: calendar) : FactPeriods.month(now, calendar: calendar)).end
        let coming: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.end > now && $0.start < end }
        let seconds: Double = coming.reduce(0) { $0 + min($1.end, end).timeIntervalSince(max($1.start, now)) }
        let label: String = isWeek ? "cette semaine" : "ce mois-ci"
        guard seconds > 0 else { return reply("Plus rien de prévu \(label).") }
        return reply("Encore \(Formatting.duration(minutes: Int((seconds / 60).rounded()))) prévues \(label).", "\(DonneesText.plural(coming.count, "créneau", "créneaux")) dans ton planning.")
    }

    /// « Combien de jours avant la fin du mois ? »
    private func daysLeft() -> AskAnswer? {
        guard says("combien de jours", "dans combien de temps"), says("fin du mois"), !has("boss", "travail", "taf", "repos", "libre", "paye", "paie") else { return nil }
        let end: Date = FactPeriods.month(now, calendar: calendar).end
        guard let left = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: end).day, let last = calendar.date(byAdding: .day, value: -1, to: end) else { return nil }
        return reply(left <= 1 ? "C'est aujourd'hui." : "\(DonneesText.plural(left - 1, "jour", "jours")).", DonneesText.capitalized(DonneesText.day(last, calendar: calendar)) + ".")
    }

    /// « J'ai pointé ? »
    private func clockedIn() -> AskAnswer? {
        guard ["j ai pointe", "est ce que j ai pointe", "j ai bien pointe", "t as pointe", "ca pointe", "je suis pointe", "ca tourne"].contains(folded) else { return nil }
        if let running = facts.running { return reply("Oui, depuis \(clock(running.start)).", nil) }
        let today: SessionFact? = facts.sessions.last { calendar.isDate($0.start, inSameDayAs: now) && $0.end != nil }
        if let done = today, let end = done.end { return reply("Rien en cours. Aujourd'hui : \(clock(done.start)) à \(clock(end)).", nil) }
        return reply("Non, rien en cours.", nil)
    }
}
