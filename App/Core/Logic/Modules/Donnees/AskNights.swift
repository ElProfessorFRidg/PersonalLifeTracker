import Foundation

/// Tes nuits de taf : combien, d'affilée, la dernière, la plus longue. Et les fériés bossés. Pur.
struct AskNights {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", source: String? = nil) -> AskAnswer {
        let known: ContratSource? = source.map { ContratSource(title: "service-public \($0)", url: AskRights.site + $0) }
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, source: known)
    }
    private func day(_ date: Date) -> String { return DonneesText.day(date, calendar: calendar) }

    /// Une nuit : au moins trois heures entre minuit et 6 h.
    static func isNight(_ shift: ShiftFact, calendar: Calendar) -> Bool {
        return [0, 1].contains { (offset: Int) -> Bool in
            guard let midnight = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: shift.start)) else { return false }
            return min(shift.end, midnight.addingTimeInterval(6 * 3_600)).timeIntervalSince(max(shift.start, midnight)) >= 3 * 3_600
        }
    }

    /// Faites, en cours et prévues, dans l'ordre.
    private var nights: [ShiftFact] {
        var list: [ShiftFact] = LivedShifts.real(facts, calendar: calendar)
        if let running = facts.running, running.activity == .work, !list.contains(where: { $0.start < now && $0.end > running.start }) {
            list.append(ShiftFact(id: running.id, start: running.start, end: now, activity: .work, placeID: running.placeID))
        }
        return list.filter { AskNights.isNight($0, calendar: calendar) }.sorted { $0.start < $1.start }
    }

    func answer() -> AskAnswer? {
        for one in [relief, inARow, count, longest, last, holidays, onCall] {
            if let found = one() { return found }
        }
        return nil
    }

    /// « La relève, c'est quand ? »
    private func relief() -> AskAnswer? {
        guard says("la releve", "ma releve"), words.count <= 6, !has("compte", "banque", "bancaire") else { return nil }
        guard let shift = facts.shifts.first(where: { $0.activity == .work && $0.start <= now && $0.end > now }) else { return reply("Pas de taf en cours à ton planning.") }
        return reply("À \(Formatting.clock(shift.end, calendar: calendar)), quand tu finis.", "D'après ton planning.", "end_of_day_countdown")
    }

    private func inARow() -> AskAnswer? {
        guard words.contains("nuits"), has("affile") || says("de suite", "a la suite") , !words.contains("max"), !has("droit") else { return nil }
        let list: [ShiftFact] = nights
        guard let index = list.lastIndex(where: { $0.start <= now && now.timeIntervalSince($0.end) < 24 * 3_600 }) ?? list.firstIndex(where: { $0.start > now }) else { return reply("Aucune nuit prévue.", "D'après ton planning.") }
        func follows(_ a: ShiftFact, _ b: ShiftFact) -> Bool { return calendar.dateComponents([.day], from: calendar.startOfDay(for: a.start), to: calendar.startOfDay(for: b.start)).day ?? 9 <= 1 }
        var first: Int = index, last: Int = index
        while first > 0, follows(list[first - 1], list[first]) { first -= 1 }
        while last + 1 < list.count, follows(list[last], list[last + 1]) { last += 1 }
        let total: Int = last - first + 1
        if total == 1 { return reply("Une seule, celle du \(day(list[index].start)).", "D'après tes heures et ton planning.", "short_night") }
        return reply("\(total) nuits, du \(day(list[first].start)) au \(day(list[last].start)).", "D'après tes heures et ton planning.", "short_night")
    }

    /// « Combien de nuits ce mois-ci ? »
    private func count() -> AskAnswer? {
        guard words.contains("combien"), words.contains("nuits"), !has("heure", "dorm", "gagn", "pay", "touch", "droit", "hotel") else { return nil }
        let period: AskPeriod = AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: FactPeriods.month(now, calendar: calendar), label: "ce mois-ci")
        let list: [ShiftFact] = nights.filter { $0.start >= period.interval.start && $0.start < period.interval.end }
        let done: Int = list.filter { $0.start <= now }.count
        let ahead: Int = list.count - done
        // Des soirées tardives sans vraie nuit : les heures de nuit répondent mieux.
        if list.isEmpty { return nil }
        if done == 0 { return reply("\(DonneesText.plural(ahead, "nuit prévue", "nuits prévues")) \(period.label).", "D'après ton planning.") }
        return reply("\(DonneesText.plural(done, "nuit", "nuits")) \(period.label)\(ahead > 0 ? ", et \(DonneesText.plural(ahead, "prévue", "prévues"))" : "").", "D'après tes heures et ton planning.")
    }

    private func longest() -> AskAnswer? {
        guard has("nuit"), says("plus longue", "plus longues"), !has("dorm") else { return nil }
        let done: [ShiftFact] = nights.filter { $0.end <= now }
        guard let best = done.max(by: { $0.end.timeIntervalSince($0.start) < $1.end.timeIntervalSince($1.start) }) else { return reply("Aucune nuit de taf notée.") }
        return reply("\(Formatting.duration(minutes: Int(best.end.timeIntervalSince(best.start) / 60))), celle du \(day(best.start)).", DonneesText.capitalized(AskRules.span(best, calendar: calendar)) + ".", "recaps")
    }

    private func last() -> AskAnswer? {
        guard says("ma derniere nuit", "derniere nuit de taf", "derniere nuit bossee"), !words.contains("combien"), !has("dorm") else { return nil }
        guard let night = nights.last(where: { $0.end <= now }) else { return reply("Aucune nuit de taf notée.") }
        return reply("\(DonneesText.capitalized(day(night.start))), \(AskRules.span(night, calendar: calendar)).", nil, "day_replay")
    }

    /// « Combien de jours fériés j'ai bossé ? » : sur un an, sauf période dite.
    private func holidays() -> AskAnswer? {
        guard words.contains("combien"), has("ferie"), has("boss", "travail", "taff"), words.contains("ai"), !has("gagn", "pay", "heure") else { return nil }
        let year: DateInterval = DateInterval(start: calendar.date(byAdding: .year, value: -1, to: now) ?? now, end: now)
        let period: AskPeriod = AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: year, label: "sur un an")
        let days: Set<Date> = Set(facts.sessions.filter { $0.activity == .work && $0.start >= period.interval.start && $0.start < period.interval.end }.map { calendar.startOfDay(for: $0.start) })
        let names: [String] = days.sorted().compactMap { SchoolCalendarRules.holiday(on: $0, calendar: calendar)?.name }
        if names.isEmpty { return reply("Aucun \(period.label).", "D'après tes heures notées.", "holiday_outlook") }
        return reply("\(names.count) \(period.label).", names.suffix(4).joined(separator: ", ") + ".", "holiday_outlook")
    }

    private func onCall() -> AskAnswer? {
        if has("astreinte"), has("pay", "remuner", "gagn", "compens", "droit") || says("c est quoi") {
            return reply("Une compensation, en argent ou en repos. Si on t'appelle, l'intervention compte comme du taf.", "Le montant est dans ta convention. À vérifier", source: "F20873")
        }
        guard says("repos de securite", "repos apres ma garde", "repos apres une garde") else { return nil }
        return reply("11 h de repos d'affilée avant de reprendre.", "À l'hôpital, les règles des médecins sont à part. À vérifier", "short_night", source: "F990")
    }
}
