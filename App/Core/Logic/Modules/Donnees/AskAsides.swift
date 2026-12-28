import Foundation

/// Les questions dites en passant : manger ce soir, finir avant 20 h, être appelé au dernier moment. Pur.
struct AskAsides {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "") -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID)
    }
    private func clock(_ date: Date) -> String { return Formatting.clock(date, calendar: calendar) }

    func answer() -> AskAnswer? {
        for one in [calledLate, dinner, endsBefore, otherHours, wrongTime, longestShift, trips] {
            if let found = one() { return found }
        }
        return nil
    }

    /// « On peut me faire venir au dernier moment ? » : le délai, pas le planning de demain.
    private func calledLate() -> AskAnswer? {
        guard says("au dernier moment", "a la derniere minute", "la veille"), says("me faire venir", "me faire bosser", "me faire travailler", "m appeler", "me rappeler", "me rajouter", "m ajouter", "me mettre"),
              has("peut", "peuvent", "droit", "normal", "legal") else { return nil }
        let hours: Double = facts.contract(on: now, calendar: calendar)?.weeklyHours ?? 0
        if hours >= HorNoticeLaw.fullTimeWeeklyHours { return reply("Pas sans te prévenir assez tôt. Le délai est dans ta convention.", "Temps plein. À vérifier", "notice_check") }
        return reply("Te le demander, oui. Te l'imposer, non : \(HorNoticeLaw.defaultWorkingDays) jours ouvrés avant, \(HorNoticeLaw.floorWorkingDays) au moins si un accord le prévoit.", "Temps partiel. À vérifier", "notice_check")
    }

    /// « À quelle heure je peux manger ce soir ? » : avant ou après ce qui est posé.
    private func dinner() -> AskAnswer? {
        guard has("mang", "dine"), says("quelle heure") || words.contains("quand"), words.contains("soir"), !words.contains("ai"), !has("pause") else { return nil }
        let base: Date = calendar.startOfDay(for: now)
        let day: Date = words.contains("demain") ? calendar.date(byAdding: .day, value: 1, to: base) ?? base : base
        guard let open = calendar.date(bySettingHour: 18, minute: 30, second: 0, of: day), let close = calendar.date(bySettingHour: 22, minute: 0, second: 0, of: day) else { return nil }
        let evening: [ShiftFact] = ShiftChain.merged(facts.shifts).filter { $0.end > open && $0.start < close }
        guard let first = evening.first, let last = evening.last else { return reply("Quand tu veux, ta soirée est libre.", "D'après ton planning dans l'app.") }
        if last.end <= close { return reply("À partir de \(clock(last.end)), quand tu finis.", "D'après ton planning dans l'app.") }
        if first.start >= open { return reply("Avant \(clock(first.start)), quand tu commences.", "D'après ton planning dans l'app.") }
        return reply("À ta pause : t'es pris de \(clock(first.start)) à \(clock(last.end)).", "D'après ton planning dans l'app.")
    }

    /// « Je finis avant 20 h quel jour ? » : les deux semaines qui viennent.
    private func endsBefore() -> AskAnswer? {
        guard says("quel jour", "quels jours"), has("fini", "termin"), let found = DonneesText.matches("(avant|apres) (\\d{1,2}) ?h", in: folded).first, found.count > 2, let hour = Int(found[2]), (1...23).contains(hour) else { return nil }
        let isBefore: Bool = found[1] == "avant"
        let limit: Date = calendar.date(byAdding: .day, value: 14, to: calendar.startOfDay(for: now)) ?? now
        let ahead: [ShiftFact] = ShiftChain.merged(facts.shifts.filter { $0.activity == .work && $0.end > now && $0.start < limit })
        if ahead.isEmpty { return reply("Aucun taf dans les deux semaines qui viennent.", "D'après ton planning dans l'app.") }
        // Le dernier créneau du jour compte : finir à 14 h puis reprendre à 18 h, c'est finir tard.
        var ends: [Date: Date] = [:]
        for shift in ahead {
            let day: Date = calendar.startOfDay(for: shift.start)
            ends[day] = max(ends[day] ?? shift.end, shift.end)
        }
        let kept: [Date] = ends.keys.sorted().filter { (day: Date) -> Bool in
            guard let end = ends[day], let mark = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) else { return false }
            return isBefore ? end <= mark : end > mark
        }
        if kept.isEmpty { return reply("Aucun jour, sur les deux semaines qui viennent.", "D'après ton planning dans l'app.") }
        let lines: [String] = kept.map { (day: Date) -> String in "\(DonneesText.capitalized(DonneesText.day(day, calendar: calendar))), à \(clock(ends[day] ?? day))" }
        return reply(lines.joined(separator: "\n"), "D'après ton planning dans l'app.")
    }

    /// « C'est quoi mon créneau le plus long ? » : fait, pas prévu.
    private func longestShift() -> AskAnswer? {
        guard says("creneau", "shift", "service", "session"), says("le plus long", "la plus longue", "mon plus long", "ma plus longue") else { return nil }
        let done: [SessionFact] = facts.sessions.filter { $0.activity == .work && $0.end != nil }
        let period: AskPeriod? = AskRules.period(words, now: now, calendar: calendar)
        let kept: [SessionFact] = period.map { (one: AskPeriod) -> [SessionFact] in done.filter { $0.start >= one.interval.start && $0.start < one.interval.end } } ?? done
        func minutes(_ one: SessionFact) -> Int { return one.countedMinutes(base: facts.base, now: now, calendar: calendar) }
        guard let best = kept.max(by: { minutes($0) == minutes($1) ? $0.start < $1.start : minutes($0) < minutes($1) }), let end = best.end else { return reply("Rien de noté \(period?.label ?? "pour l'instant").") }
        return reply("\(Formatting.duration(minutes: minutes(best))), le \(DonneesText.day(best.start, calendar: calendar)).", "De \(clock(best.start)) à \(clock(end)).", "day_replay")
    }

    /// « Combien de trajets j'ai faits ? » : le compte est avec leurs temps.
    private func trips() -> AskAnswer? {
        guard says("combien de trajets"), !has("cout", "coute", "paye", "euro") else { return nil }
        return reply("Tes trajets et leurs vrais temps sont là.", nil, "travel_calibration")
    }

    /// « Je veux moins bosser », « je voudrais passer à 15 h par semaine ».
    private func otherHours() -> AskAnswer? {
        guard has("veux", "voudrais", "aimerais", "peux"), !has("combien", "gagn", "touch") else { return nil }
        let isLess: Bool = says("moins bosser", "moins travailler", "bosser moins", "travailler moins")
        let named: Int? = DonneesText.matches(" passer a (\\d{1,2}) ?h", in: " " + folded).first.flatMap { $0.count > 1 ? Int($0[1]) : nil }
        guard isLess || named != nil && says("par semaine", "la semaine", "hebdo") else { return nil }
        let current: Double = facts.contract(on: now, calendar: calendar)?.weeklyHours ?? 0
        if let hours = named, current > 0, Double(hours) > current {
            var more: AskAnswer = reply("Ça se demande par écrit, et ça change ton contrat. Le message est prêt.", nil, "work_messages")
            more.message = .moreHours
            return more
        }
        return reply("Ça se demande par écrit, et ça change ton contrat.", nil, "work_messages")
    }

    /// « Je suis arrivé en avance hier » : l'heure se corrige d'une phrase.
    private func wrongTime() -> AskAnswer? {
        guard has("arrive", "commence"), says("je suis", "j ai"), says("en avance", "plus tot", "plus tard", "en retard"),
              words.contains("hier") || words.contains(where: { DonneesText.weekdays.contains($0) }), !words.contains(where: { $0.contains { $0.isNumber } }) else { return nil }
        let day: String = words.first { DonneesText.weekdays.contains($0) } ?? "hier"
        return reply("Dis-moi l'heure, « j'ai commencé à 13h45 \(day) ».")
    }
}
