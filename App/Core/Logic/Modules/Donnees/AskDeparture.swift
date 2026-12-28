import Foundation

/// « Je me lève à quelle heure demain ? », « je me couche à quelle heure ? », « je pars à quelle heure ? » : le réveil et le départ calculés d'après le prochain créneau. Pur.
struct AskDeparture {
    let words: [String]
    let settings: WakeAlarmSettings
    let facts: AppFacts
    let now: Date
    let calendar: Calendar
    /// Minutes de trajet jusqu'au créneau, 0 si le lieu n'est pas connu.
    let travel: (ShiftFact) -> Int
    /// Marge comprise dans `travel`, dite à part.
    var marginMinutes: Int = 0

    func answer() -> AskAnswer? {
        let asksWake: Bool = DonneesText.hasStem(words, ["lever", "leve", "reveil", "debout"]) && !words.contains("reveillon")
        let asksLeaving: Bool = DonneesText.hasStem(words, ["pars", "parte", "partir", "decoll"]) && (words.contains("heure") || words.contains("quand"))
        let text: String = words.joined(separator: " ")
        // « À partir de quelle heure », « je pars en vacances quand », « je suis parti à quelle heure » parlent d'autre chose.
        if words.contains("ai") || words.contains("suis") || text.contains("a partir") || DonneesText.hasStem(words, ["vacance", "conge"]) { return nil }
        // « Je peux dormir jusqu'à quelle heure samedi ? » : le réveil de samedi, pas le coucher de ce soir.
        let sleepsIn: Bool = text.contains("jusqu a quelle heure") && day != nil
        if !sleepsIn, DonneesText.hasStem(words, ["couch", "dodo", "dormir", "dorme", "dors", "sommeil"]) { return bed }
        guard sleepsIn && DonneesText.hasStem(words, ["dormir", "dors"]) || asksWake || asksLeaving else { return nil }
        guard let shift = first else {
            if sleepsIn { return AskAnswer(text: "Rien de prévu \(DonneesText.nearDay(day ?? now, now: now, calendar: calendar)), dors tant que tu veux.", basis: "D'après ton planning dans l'app.", understood: true) }
            return AskAnswer(text: day == nil ? "J'ai aucun créneau à venir." : "Rien de prévu \(DonneesText.day(day ?? now, calendar: calendar)).",
                             basis: "D'après ton planning dans l'app.", understood: true)
        }
        let minutes: Int = max(0, travel(shift))
        let leaving: Date = shift.start.addingTimeInterval(TimeInterval(-minutes * 60))
        let name: String = DonneesText.day(shift.start, calendar: calendar)
        let what: String = "\(shift.activity.title) à \(Formatting.clock(shift.start, calendar: calendar))"
        let margin: String = marginMinutes > 0 ? ", \(Formatting.duration(minutes: marginMinutes)) de marge" : ""
        let trip: String = minutes > 0 ? "\(Formatting.duration(minutes: max(0, minutes - marginMinutes))) pour y aller\(margin)" : "trajet inconnu"
        if asksLeaving {
            // Sans trajet connu, l'heure du créneau n'est pas une heure de départ.
            if minutes == 0 {
                return AskAnswer(text: "Tu commences à \(Formatting.clock(shift.start, calendar: calendar)) \(name). Donne-moi ton trajet et je te dis quand partir.", basis: nil, understood: true, moduleID: "travel_departure")
            }
            return AskAnswer(text: "Pars à \(Formatting.clock(leaving, calendar: calendar)) \(name).", basis: "\(what), \(trip).", understood: true)
        }
        let wake: Date = leaving.addingTimeInterval(TimeInterval(-settings.prepMinutes * 60))
        return AskAnswer(text: "Debout à \(Formatting.clock(wake, calendar: calendar)) \(name).",
                         basis: "\(what), \(trip), \(Formatting.duration(minutes: settings.prepMinutes)) pour te préparer.", understood: true)
    }

    /// La nuit qui vient : le premier créneau du lendemain, moins le trajet, la préparation et 8 h de sommeil.
    private var bed: AskAnswer {
        // À 1 h du matin, la nuit qui vient est celle d'aujourd'hui.
        let isLate: Bool = calendar.component(.hour, from: now) < 5
        let morning: Date = calendar.date(byAdding: .day, value: isLate ? 0 : 1, to: calendar.startOfDay(for: now)) ?? now
        let ahead: [ShiftFact] = facts.shifts.filter { $0.start > now && $0.start >= morning && calendar.isDate($0.start, inSameDayAs: morning) }
        guard let shift = ahead.min(by: { $0.start < $1.start }) else {
            // En plein service de nuit, dormir vient après.
            if isLate, let current = facts.shifts.first(where: { $0.activity == .work && $0.start <= now && $0.end > now }) {
                return AskAnswer(text: "Tu finis à \(Formatting.clock(current.end, calendar: calendar)), puis dors tant que tu veux.", basis: "D'après ton planning dans l'app.", understood: true)
            }
            return AskAnswer(text: "Rien de prévu \(isLate ? "aujourd'hui" : "demain"), dors tant que tu veux.", basis: "D'après ton planning dans l'app.", understood: true)
        }
        let minutes: Int = max(0, travel(shift))
        let what: String = "\(shift.activity.title) à \(Formatting.clock(shift.start, calendar: calendar))"
        let ends: [Date] = facts.shifts.filter { $0.end <= shift.start }.map { $0.end } + [now]
        let end: Date = ends.max() ?? now
        let night: ShortNightResult = ShortNightResult(lastEnd: end, nextStart: shift.start, restMinutes: Int(shift.start.timeIntervalSince(end)) / 60, thresholdMinutes: 0)
        guard let plan = ShortNightRules.plan(night, readyMinutes: minutes + settings.prepMinutes, calendar: calendar) else {
            return AskAnswer(text: "\(what) seulement, dors tant que tu veux.", basis: "D'après ton planning dans l'app.", understood: true)
        }
        let wake: String = Formatting.clock(plan.wake, calendar: calendar)
        let text: String = plan.sleepMinutes >= ShortNightRules.wantedSleep ? "Au lit à \(Formatting.clock(plan.bed, calendar: calendar)) pour dormir 8 h."
            : "Dès que tu peux : \(Formatting.duration(minutes: plan.sleepMinutes)) de sommeil au plus."
        return AskAnswer(text: text, basis: "\(what), debout à \(wake).", understood: true)
    }

    private var day: Date? {
        let today: Date = calendar.startOfDay(for: now)
        if words.contains("demain") { return calendar.date(byAdding: .day, value: words.contains("apres") ? 2 : 1, to: today) }
        if words.contains("aujourd") || words.contains("soir") { return today }
        return AskContext.namedDay(words, now: now, calendar: calendar, future: true) ?? DonneesText.weekdayDate(words, now: now, calendar: calendar, future: true)
    }

    /// Le premier créneau du jour nommé, sinon du prochain jour prévu.
    private var first: ShiftFact? {
        let ahead: [ShiftFact] = facts.shifts.filter { $0.start > now }.sorted { $0.start < $1.start }
        guard let day = day else { return ahead.first }
        return ahead.first { calendar.isDate($0.start, inSameDayAs: day) }
    }
}
