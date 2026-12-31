import Foundation

/// « Si je fais 25 h cette semaine », « si je me lève à 6h » : une supposition, pas ce qui est noté.
struct AskIf {
    let words: [String]
    let folded: String
    let question: String
    let facts: AppFacts
    let school: SchoolBreak?
    let now: Date
    let calendar: Calendar
    /// En pour cent.
    let netRatio: Double?
    let money: (Double) -> String

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "") -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID)
    }
    private var rate: Double? {
        guard let one = facts.contract(on: now, calendar: calendar) else { return nil }
        return facts.hourlyGross(on: now, contract: one)
    }

    func answer() -> AskAnswer? {
        for one in [otherEnd, tonight, madeUpHours, daysForMoney, bedtime, beforeBreak] {
            if let found = one() { return found }
        }
        return nil
    }

    /// « Combien si je reste jusqu'à 20h ? », « si je pars à 16h je perds combien ? » : le service d'aujourd'hui, avec une autre fin.
    private func otherEnd() -> AskAnswer? {
        guard words.contains("si"), has("combien", "gagn", "perd", "touch"),
              let m = DonneesText.matches(" si je (?:reste jusqu a|reste jusque|pars a|finis a|termine a|m arrete a) (\\d{1,2}) ?h(?:eures?)? ?([0-5]\\d)? ", in: " " + folded + " ").first, let hour = Int(m[1]), hour < 25,
              let rate = rate, rate > 0 else { return nil }
        let shift: ShiftFact? = facts.shifts.first { $0.activity == .work && $0.end > now && calendar.isDate($0.start, inSameDayAs: now) }
        guard let start = facts.running.flatMap({ $0.activity == .work ? $0.start : nil }) ?? shift?.start,
              var end = calendar.date(bySettingHour: hour % 24, minute: Int(m[2]) ?? 0, second: 0, of: start) else { return nil }
        if end <= start { end = calendar.date(byAdding: .day, value: 1, to: end) ?? end }
        let minutes: Int = Int(end.timeIntervalSince(start) / 60)
        guard minutes > 0, minutes <= 16 * 60 else { return nil }
        func worth(_ to: Date) -> Double {
            return facts.gross(of: [ShiftFact(start: start, end: to, placeID: shift?.placeID, employerID: shift?.employerID)], now: now, calendar: calendar) ?? to.timeIntervalSince(start) / 3600 * rate
        }
        func pay(_ gross: Double) -> String {
            return netRatio.map { "\(money(gross * $0 / 100)) net" } ?? "\(money(gross)) brut"
        }
        let total: String = "\(Formatting.duration(minutes: minutes)) aujourd'hui, environ \(pay(worth(end)))"
        let basis: String = "Pause pas enlevée, \(facts.rateNote). Estimation."
        guard let planned = shift?.end, planned != end else { return reply("\(total).", basis, "simulator") }
        let gap: Int = Int(end.timeIntervalSince(planned) / 60)
        return reply("\(pay(abs(worth(end) - worth(planned)))) \(gap > 0 ? "de plus" : "de moins"), pour \(Formatting.duration(minutes: abs(gap))).", "\(total). \(basis)", "simulator")
    }

    /// « Combien j'aurai fait ce soir ? » : ce qui est fait, plus ce qui reste.
    private func tonight() -> AskAnswer? {
        guard words.contains("combien"), says("j aurai fait", "j aurai bosse", "j aurai travaille", "j aurai gagne"), says("ce soir", "aujourd hui", "a la fin de la journee", "en sortant", "en partant") else { return nil }
        let today: DateInterval = FactPeriods.day(now, calendar: calendar)
        let done: Int = facts.minutes(in: today, activity: .work, now: now, calendar: calendar)
        let ahead: Int = facts.shifts.filter { $0.activity == .work && $0.end > now && $0.start < today.end }.reduce(0) { $0 + $1.minutesLeft(now) }
        guard done + ahead > 0 else { return reply("Pas de taf aujourd'hui.", nil) }
        let hours: String = Formatting.duration(minutes: done + ahead)
        guard has("gagn"), let rate = rate, rate > 0 else { return reply("\(hours) aujourd'hui.", "\(DonneesText.doneAndAhead(done, ahead)).") }
        let next: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.end > now && $0.start < today.end }
        let plain: Double = Double(done + ahead) / 60 * rate
        // Ce qui est fait compte déjà ses majorations ; le reste du créneau aussi.
        let sure: Double? = facts.grossEstimate(in: DateInterval(start: today.start, end: today.end), now: now, calendar: calendar)
        let left: Double? = next.isEmpty ? 0 : facts.gross(of: next.map { ShiftFact(id: $0.id, start: max($0.start, now), end: $0.end, placeID: $0.placeID, employerID: $0.employerID) }, now: now, calendar: calendar)
        let gross: Double = facts.payRules == .none ? plain : (sure.flatMap { (a: Double) -> Double? in left.map { a + $0 } } ?? plain)
        return reply("Environ \(netRatio.map { "\(money(gross * $0 / 100)) net" } ?? "\(money(gross)) brut"), pour \(hours).", "\(DonneesText.capitalized(facts.rateNote)). Estimation.", "simulator")
    }

    /// « Si je fais 25h cette semaine je touche combien ? » : ces 25 h, pas celles du planning.
    private func madeUpHours() -> AskAnswer? {
        guard says("si je fais", "si je bosse", "si je travaille", "si j ai", "si je faisais", "si je taffe"), has("combien", "gagn", "touch", "paye"),
              !says("de plus", "en plus", "par jour", "par nuit", "h par mois", "heures par mois"), !has("nuit", "dimanche", "ferie", "pause", "conge", "trajet"),
              ScheduleTextParser.parseRanges(in: question).isEmpty,
              let said = DonneesText.matches("(?i)\\b(?:si je|si j['’]ai)\\b[^\\d]{0,14}(\\d{1,3})\\s?(?:h|heures?)\\s?(\\d{2})?\\b(?!\\s*(?:à|-|/)?\\s*\\d)", in: question).first, said.count > 2, let hours = Int(said[1]), hours > 0,
              let rate = rate, rate > 0 else { return nil }
        // « 20 h par semaine » : la paie se compte au mois.
        let isWeekly: Bool = says("par semaine", "la semaine", "chaque semaine", "toutes les semaines")
        let gross: Double = (Double(hours) + Double(Int(said[2]) ?? 0) / 60) * rate * (isWeekly ? 52.0 / 12 : 1)
        let net: String = netRatio.map { ", soit \(money(gross * $0 / 100)) net" } ?? ""
        return reply("Environ \(money(gross)) brut\(net)\(isWeekly ? " par mois" : "").", "Sans majoration.", "simulator")
    }

    /// « Il me faut combien de samedis pour 500 € ? » : ton samedi habituel, multiplié.
    private func daysForMoney() -> AskAnswer? {
        guard words.contains("combien"), let cents = AskPrice.cents(in: question), cents > 0, let rate = rate, rate > 0,
              let index = DonneesText.weekdays.firstIndex(where: { folded.contains("combien de \($0)") }) else { return nil }
        let name: String = DonneesText.weekdays[index]
        let from: Date = calendar.date(byAdding: .month, value: -3, to: now) ?? now
        let past: [Int] = facts.sessions.filter { $0.activity == .work && $0.start >= from }.compactMap { (one: SessionFact) -> Int? in
            guard let end = one.end, calendar.component(.weekday, from: one.start) == index + 1 else { return nil }
            return Int(end.timeIntervalSince(one.start) / 60)
        }
        let planned: [Int] = facts.shifts.filter { $0.activity == .work && calendar.component(.weekday, from: $0.start) == index + 1 }.map { Int($0.end.timeIntervalSince($0.start) / 60) }
        let lengths: [Int] = (past.isEmpty ? planned : past).sorted()
        guard !lengths.isEmpty, lengths[lengths.count / 2] >= 30 else { return nil }
        let usual: Int = (lengths[lengths.count / 2] + 7) / 15 * 15
        let hourly: Double = rate * (netRatio ?? 100) / 100
        let count: Int = max(1, Int((Double(cents) / 100 / (Double(usual) / 60 * hourly)).rounded(.up)))
        return reply("\(DonneesText.plural(count, name, name + "s")) de \(Formatting.duration(minutes: usual)).", "Estimation au \(netRatio == nil ? "brut" : "net"), sans majoration.", "simulator")
    }

    /// « Je dors combien si je me lève à 6h ? », « je me couche à quelle heure si je me lève à 7h ? »
    private func bedtime() -> AskAnswer? {
        guard has("leve", "reveil"), words.contains("si") || words.contains("pour"), has("dors", "dormir", "couche"),
              let said = DonneesText.matches("(?i)(?:l[èe]ve|r[ée]veille|lever|r[ée]veiller)\\s+(?:à|a|vers)\\s+(\\d{1,2})\\s?(?:h|:)\\s?(\\d{2})?", in: question).first, said.count > 2, let hour = Int(said[1]), hour < 13 else { return nil }
        let wake: Int = hour * 60 + (Int(said[2]) ?? 0)
        func clock(_ sleep: Int) -> String {
            let at: Int = ((wake - sleep) % 1440 + 1440) % 1440
            return String(format: "%02d:%02d", at / 60, at % 60)
        }
        return reply("Dors à \(clock(480)) pour 8 h, à \(clock(420)) pour 7 h.", nil, "wake_alarm")
    }

    /// « Combien de semaines avant les vacances ? » : les scolaires, si rien d'autre n'est noté.
    private func beforeBreak() -> AskAnswer? {
        if says("vacances zone", "vacances de la zone") { return reply("Les dates de chaque zone sont dans le calendrier scolaire.", nil, "school_calendar") }
        guard has("vacance"), words.contains("combien"), words.contains("avant"), has("semaine", "jour"), !has("conge", "taf", "boss", "travail"), !facts.leaves.contains(where: { $0.endDay >= calendar.startOfDay(for: now) }) else { return nil }
        let today: Date = calendar.startOfDay(for: now)
        guard let school = school, let start = SchoolCalendarRules.parseDay(school.startDay, calendar: calendar), start > today else { return nil }
        let days: Int = calendar.dateComponents([.day], from: today, to: start).day ?? 0
        let text: String = has("semaine") && days >= 7 ? DonneesText.plural(days / 7, "semaine", "semaines") + (days % 7 == 0 ? "" : " et " + DonneesText.plural(days % 7, "jour", "jours")) : DonneesText.plural(days, "jour", "jours")
        return reply("\(text).", "\(school.name), le \(DonneesText.day(start, calendar: calendar)).", "school_calendar")
    }
}
