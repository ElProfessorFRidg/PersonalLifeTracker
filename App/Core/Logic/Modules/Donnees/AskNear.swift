import Foundation

/// Ce qu'on demande sans dire le nom de la fonction : l'heure d'hier, ta semaine type, la moto, le trajet. Pur.
struct AskNear {
    let words: [String]
    let folded: String
    let facts: AppFacts
    var knowsTeam: Bool = true
    var hasGrades: Bool = true
    let now: Date
    let calendar: Calendar

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "") -> AskAnswer { return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID) }
    private var today: Date { return calendar.startOfDay(for: now) }

    func answer() -> AskAnswer? {
        for one in [clock, resume, beforeWork, nextLongDay, inARow, busiestWeek, gap, ending, freeWeekend, holiday, tracked, usualWeek, weekNumber, team, money, things] {
            if let found = one() { return found }
        }
        return nil
    }

    // MARK: Tes heures

    /// « J'ai fini à quelle heure hier ? », « je suis arrivé à quelle heure ce matin ? »
    private func clock() -> AskAnswer? {
        guard says("quelle heure"), words.contains("ai") || words.contains("suis"), !has("habitude", "general", "moyenne", "cours", "leve", "couche") else { return nil }
        let isEnd: Bool = has("fini", "termin", "parti", "sorti", "debauch")
        guard isEnd || has("arriv", "commenc", "embauch", "debut") else { return nil }
        let day: Date
        if let index = words.firstIndex(of: "hier") {
            day = calendar.date(byAdding: .day, value: index > 0 && words[index - 1] == "avant" ? -2 : -1, to: today) ?? today
        } else {
            day = AskContext.namedDay(words, now: now, calendar: calendar, future: false) ?? DonneesText.weekdayDate(words, now: now, calendar: calendar, future: false) ?? today
        }
        var list: [SessionFact] = facts.sessions.filter { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) }.sorted { $0.start < $1.start }
        // Une nuit commencée hier soir, en cours ou finie ce matin.
        if list.isEmpty, day == today, let night = AskNight.current(facts, now: now, calendar: calendar) { list = [night] }
        guard let first = list.first, let last = list.last else { return reply("Rien de noté en taf \(DonneesText.day(day, calendar: calendar)).") }
        if !isEnd { return reply("\(Formatting.clock(first.start, calendar: calendar)).", DonneesText.capitalized(DonneesText.day(day, calendar: calendar)), "day_replay") }
        guard let end = last.end else { return reply("Pas encore fini, d'après tes heures.") }
        return reply("\(Formatting.clock(end, calendar: calendar)).", DonneesText.capitalized(DonneesText.day(day, calendar: calendar)), "day_replay")
    }

    /// « Je reprends quand ? »
    private func resume() -> AskAnswer? {
        guard says("je reprends", "je recommence", "ca reprend"), words.contains("quand") || says("quel jour", "quelle heure"), !has("cours", "ecole", "lycee", "fac") else { return nil }
        guard let next = facts.shifts.filter({ $0.activity == .work && $0.start > now }).min(by: { $0.start < $1.start }) else { return reply("Rien de prévu en taf.", "D'après ton planning dans l'app.") }
        return reply("\(DonneesText.capitalized(DonneesText.day(next.start, calendar: calendar))) à \(Formatting.clock(next.start, calendar: calendar)).", "D'après ton planning dans l'app.")
    }

    /// « J'ai le temps de manger avant le taf ? » : l'heure du prochain créneau et ce qu'il reste d'ici là.
    private func beforeWork() -> AskAnswer? {
        guard says("le temps de", "le temps pour"), words.contains("avant"), has("taf", "boss", "travail", "boulot", "job", "bouger", "partir") else { return nil }
        guard let next = facts.shifts.filter({ $0.activity == .work && $0.start > now }).min(by: { $0.start < $1.start }) else { return reply("Oui, rien de prévu en taf.", "D'après ton planning dans l'app.") }
        let start: String = Formatting.clock(next.start, calendar: calendar)
        if !calendar.isDate(next.start, inSameDayAs: now) { return reply("Large. Tu reprends \(DonneesText.day(next.start, calendar: calendar)) à \(start).", "D'après ton planning dans l'app.") }
        return reply("Tu commences à \(start), dans \(Formatting.duration(minutes: max(1, Int((next.start.timeIntervalSince(now) / 60).rounded())))).", "Trajet à enlever.", "travel_departure")
    }

    /// Une longue journée : 7 h de taf ou plus.
    private func nextLongDay() -> AskAnswer? {
        guard has("prochain"), has("long", "gross"), has("journee", "shift", "creneau"), !has("semaine", "mois") else { return nil }
        let coming: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.start > now }
        let days: [Date: Int] = coming.reduce(into: [:]) { (sum: inout [Date: Int], one: ShiftFact) in sum[calendar.startOfDay(for: one.start), default: 0] += one.minutes }
        guard let day = days.filter({ $0.value >= 420 }).keys.min(), let minutes = days[day] else { return reply("Aucune journée de 7 h ou plus en vue.", "D'après ton planning dans l'app.") }
        return reply("\(DonneesText.capitalized(DonneesText.day(day, calendar: calendar))), \(Formatting.duration(minutes: minutes)).", "D'après ton planning dans l'app.")
    }

    /// « Combien d'heures d'affilée samedi ? » : le plus long créneau du jour, sans confondre avec les jours d'affilée.
    private func inARow() -> AskAnswer? {
        guard says("d affilee"), words.contains("heures"), !words.contains("jours"), facts.shifts.contains(where: { $0.activity == .work }) else { return nil }
        guard let day = AskContext.namedDay(words, now: now, calendar: calendar, future: true) ?? DonneesText.weekdayDate(words, now: now, calendar: calendar, future: true) else { return nil }
        guard let best = facts.shifts.filter({ $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) }).max(by: { $0.minutes < $1.minutes }) else { return reply("Rien de prévu en taf \(DonneesText.day(day, calendar: calendar)).", "D'après ton planning dans l'app.") }
        return reply("\(Formatting.duration(minutes: best.minutes)), \(AskRules.span(best, calendar: calendar)).", DonneesText.capitalized(DonneesText.day(day, calendar: calendar)))
    }

    /// « Quelle semaine je bosse le plus ? » : celles du planning à venir.
    private func busiestWeek() -> AskAnswer? {
        let isCalm: Bool = says("la plus calme", "la plus cool", "la plus legere", "la plus tranquille", "le moins")
        guard says("quelle semaine", "ma semaine"), isCalm || says("le plus", "la plus chargee"), !words.contains("ai") else { return nil }
        let coming: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.start >= today }
        let weeks: [Date: Int] = coming.reduce(into: [:]) { (sum: inout [Date: Int], one: ShiftFact) in sum[FactPeriods.week(one.start, calendar: calendar).start, default: 0] += one.minutes }
        let top = isCalm ? weeks.min(by: { $0.value == $1.value ? $0.key < $1.key : $0.value < $1.value }) : weeks.max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value })
        guard let best = top else { return reply("Rien de prévu en taf.", "D'après ton planning dans l'app.") }
        return reply("Celle du \(DonneesText.day(best.key, calendar: calendar)) : \(Formatting.duration(minutes: best.value)).", "D'après ton planning dans l'app.")
    }

    /// « Combien de temps entre mes deux tafs demain ? »
    private func gap() -> AskAnswer? {
        let asksGap: Bool = says("entre mes") && has("taf", "shift", "creneau", "service", "boulot", "job") || says("de trou") && !has("cours")
        guard asksGap, words.contains("combien") || says("le temps"), let day = AskContext.nextDay(words, now: now, calendar: calendar) ?? Optional(today) else { return nil }
        let list: [ShiftFact] = facts.shifts.filter { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) }.sorted { $0.start < $1.start }
        let name: String = DonneesText.day(day, calendar: calendar)
        guard list.count > 1 else { return reply(list.isEmpty ? "Rien de prévu en taf \(name)." : "Un seul créneau \(name).", "D'après ton planning dans l'app.") }
        let gaps: [String] = zip(list, list.dropFirst()).map { (a: ShiftFact, b: ShiftFact) -> String in
            "\(Formatting.duration(minutes: max(0, Int((b.start.timeIntervalSince(a.end) / 60).rounded())))), de \(Formatting.clock(a.end, calendar: calendar)) à \(Formatting.clock(b.start, calendar: calendar))"
        }
        return reply(DonneesText.capitalized(gaps.joined(separator: ", puis ")) + ".", DonneesText.capitalized(name))
    }

    /// « Je finis dans combien de temps ? » : la fin du créneau en cours, sinon du prochain aujourd'hui.
    private func ending() -> AskAnswer? {
        let asksLeft: Bool = says("dans combien de temps") && has("fini", "sort", "termin", "libre")
        guard asksLeft || says("fin de ma journee", "fin de journee"), !has("cours"), !words.contains("ai") else { return nil }
        let list: [ShiftFact] = AskNight.ahead(facts, now: now, calendar: calendar)
        guard let last = list.map({ $0.end }).max() else { return reply("Rien de prévu en taf aujourd'hui.", "D'après ton planning dans l'app.") }
        let left: Int = max(1, Int((last.timeIntervalSince(now) / 60).rounded()))
        return reply("Dans \(Formatting.duration(minutes: left)), à \(Formatting.clock(last, calendar: calendar)).", "D'après ton planning dans l'app.", "end_of_day_countdown")
    }

    /// « C'est quand mon prochain week-end libre ? » : samedi et dimanche sans rien, tant que le planning est connu.
    private func freeWeekend() -> AskAnswer? {
        guard says("week end", "weekend", "week ends"), !words.contains("suis") || words.contains("quand"), has("libre", "repos", "off", "complet", "entier") || words.contains("partir"), words.contains("prochain") && has("libre", "repos", "off", "complet", "entier") || words.contains("quand") else { return nil }
        guard let ahead = LivedShifts.ahead(facts, now: now, calendar: calendar) else { return reply("Rien de prévu : le prochain est libre.", "D'après ton planning dans l'app.") }
        let known: [ShiftFact] = ahead.facts.shifts.filter { $0.activity != .personal && $0.end > now }
        let last: Date = ahead.last
        let basis: String = ahead.isUsual ? "D'après ton planning et tes jours d'habitude." : "D'après ton planning dans l'app."
        let toSaturday: Int = (7 - calendar.component(.weekday, from: today)) % 7
        for week in 0..<12 {
            guard let saturday = calendar.date(byAdding: .day, value: toSaturday + 7 * week, to: today), let sunday = calendar.date(byAdding: .day, value: 1, to: saturday),
                  let monday = calendar.date(byAdding: .day, value: 2, to: saturday), saturday <= last else { break }
            if known.contains(where: { $0.start < monday && $0.end > saturday }) { continue }
            return reply("\(DonneesText.capitalized(DonneesText.day(saturday, calendar: calendar))) et \(DonneesText.day(sunday, calendar: calendar)).", basis, "weekend_preview")
        }
        return reply("Aucun d'ici \(DonneesText.day(last, calendar: calendar)).", basis, "weekend_preview")
    }

    /// « Demain c'est férié ? »
    private func holiday() -> AskAnswer? {
        guard has("ferie"), !has("paye", "gagn", "touch", "major", "boss", "travail", "taf", "combien", "prochain"), !words.contains("quand") else { return nil }
        let isToday: Bool = says("aujourd hui")
        guard let day = isToday ? today : AskContext.nextDay(words, now: now, calendar: calendar) else { return nil }
        guard let found = SchoolCalendarRules.holiday(on: day, calendar: calendar) else { return reply("Non.", DonneesText.capitalized(DonneesText.day(day, calendar: calendar)), "holiday_outlook") }
        return reply("Oui : \(found.name).", DonneesText.capitalized(DonneesText.day(day, calendar: calendar)), "holiday_outlook")
    }

    /// Ce que l'app surveille déjà : les retards, les heures oubliées, l'avance sur le contrat, le repos.
    private func tracked() -> AskAnswer? {
        if says("en retard"), has("combien", "fois", "souvent"), words.contains("ai") || words.contains("suis") { return reply("Tes retards sont dans leur carnet.", nil, "delay_log") }
        if has("oubli"), has("heure", "session", "creneau"), has("not", "pointe", "rat") { return reply("Les trous repérés sont là.", nil, "missing_hours") }
        if says("heures d avance", "heures de retard", "en avance sur mes heures"), !words.contains("demain") {
            return AskContext(words: words, folded: folded, facts: facts, now: now, calendar: calendar).contractLeft()
        }
        if says("entre deux"), has("shift", "creneau", "jour", "taf", "service", "journee") { return reply("11 heures de repos au moins.", "Avant 18 ans : 12 heures. À vérifier", "short_night") }
        return nil
    }

    /// Les jours où tu bosses au moins une semaine sur deux, avec leurs heures du milieu.
    private func usualWeek() -> AskAnswer? {
        guard says("semaine type", "semaine normale", "semaine habituelle", "semaine typique") else { return nil }
        let from: Date = calendar.date(byAdding: .day, value: -56, to: today) ?? today
        let list: [SessionFact] = facts.sessions.filter { $0.activity == .work && $0.end != nil && $0.start >= from }
        guard let oldest = list.map({ $0.start }).min() else { return reply("Il me faut quelques semaines d'heures notées.") }
        let weeks: Int = max(1, ((calendar.dateComponents([.day], from: oldest, to: now).day ?? 0) + 6) / 7)
        func middle(_ values: [Int]) -> Int { return values.sorted()[values.count / 2] / 15 * 15 }
        func minute(_ date: Date) -> Int { return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date) }
        func text(_ value: Int) -> String { return String(format: "%02d:%02d", value / 60 % 24, value % 60) }
        let lines: [String] = [2, 3, 4, 5, 6, 7, 1].compactMap { (weekday: Int) -> String? in
            let own: [SessionFact] = list.filter { calendar.component(.weekday, from: $0.start) == weekday }
            let days: Int = Set(own.map { calendar.startOfDay(for: $0.start) }).count
            guard days >= 2, days * 2 >= weeks else { return nil }
            return "\(DonneesText.capitalized(DonneesText.weekdays[weekday - 1])) : \(text(middle(own.map { minute($0.start) }))) à \(text(middle(own.compactMap { $0.end }.map { minute($0) })))"
        }
        if lines.isEmpty { return reply("Ça change toutes les semaines.", "Sur tes deux derniers mois.", "pattern_detection") }
        return reply(lines.joined(separator: "\n"), "Sur tes deux derniers mois.", "pattern_detection")
    }

    private func weekNumber() -> AskAnswer? {
        guard says("on est quelle semaine", "quelle semaine on est", "numero de semaine", "numero de la semaine", "c est quelle semaine") else { return nil }
        var iso: Calendar = Calendar(identifier: .iso8601)
        iso.timeZone = calendar.timeZone
        return reply("Semaine \(iso.component(.weekOfYear, from: now)).")
    }

    // MARK: Les autres

    private func team() -> AskAnswer? {
        // Avec une équipe, `AskTeam` donne les noms.
        if knowsTeam { return nil }
        if words.contains("remplacer") || words.contains("remplace"), words.contains("qui") || words.contains("quelqu") { return reply("Ajoute ton équipe, et je te dirai qui est libre.", nil, "team_swaps") }
        // « Je bosse chez qui demain ? » demande l'endroit.
        if says("chez qui"), has("boss", "travail", "taf") { return AskRules.planning(words + ["ou"], facts: facts, now: now, calendar: calendar) }
        if says("y a qui", "il y a qui", "qui est la", "avec qui") { return reply("Ajoute ton équipe, et je te dirai qui est là.", nil, "team_swaps") }
        return nil
    }

    // MARK: Tes sous

    private func money() -> AskAnswer? {
        if has("patron", "patronne", "employeur", "boite", "chef"), words.contains("doit") || words.contains("doivent") { return reply("Tout ce qu'on te doit est réuni dans Paie.", nil, "pay") }
        if says("fin du mois"), has("reste", "restera", "aurai"), !has("heure", "boss", "taf") { return reply("Ta paie estimée, moins ce qui part, est dans « Fin de mois ».", nil, "month_forecast") }
        if has("trajet", "essence", "transport"), has("coute", "cout") || says("me revient") { return reply("Ton trajet, compté en argent et en heures de taf.", nil, "travel_cost") }
        if says("assez pour", "assez d argent pour", "assez de sous pour"), words.contains("quand") { return reply("Ta date est dans tes objectifs d'épargne.", nil, "savings") }
        return nil
    }

    // MARK: Le reste

    private func things() -> AskAnswer? {
        if words.contains("quoi"), has("achet"), !has("cadeau") { return reply("Ta liste est rangée par rayon.", nil, "shopping_list") }
        if words.contains("repas"), has("coute", "cout", "depens") { return reply("Tes repas notés sont dans Frais.", nil, "expenses") }
        if words.contains("matricule") || words.contains("identifiant") || says("numero de badge", "numero de mon badge", "numero de vestiaire"), words.contains("quoi") || words.contains("quel") || words.contains("retrouve") || words.first == "mon" {
            return reply("Il est dans tes mémos, si tu l'as noté.", nil, "place_memos")
        }
        if words.contains("code"), has("casier", "vestiaire", "alarme", "porte", "badge", "wifi", "immeuble", "coffre") { return reply("Il est dans tes mémos, si tu l'as noté.", nil, "place_memos") }
        if !hasGrades, has("moyenne"), !has("heure", "gagn", "boss", "travail", "taf", "semaine", "mois", "jour", "paie", "euro", "dors", "sommeil", "bac") {
            return reply("Dis-moi « 14 en maths », je compte la suite.", nil, "grades")
        }
        return nil
    }
}
