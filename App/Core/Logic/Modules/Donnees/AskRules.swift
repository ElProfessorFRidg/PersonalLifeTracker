import Foundation

struct AskAnswer: Equatable {
    let text: String
    /// Sur quoi le calcul s'appuie.
    let basis: String?
    let understood: Bool
}

struct AskPeriod: Equatable {
    let interval: DateInterval
    /// "en octobre 2026", "cette semaine"...
    let label: String
}

/// Questions en français sur les données, par règles. Aucun modèle, aucun calcul inventé (section 137, repli sans modèle).
enum AskRules {
    static let suggestions: [String] = [
        "Combien j'ai bossé cette semaine ?",
        "Je bosse quand ?",
        "Combien j'ai gagné ce mois-ci ?",
        "Je finis à quelle heure ?",
        "Combien de dimanches cette année ?",
        "Il finit quand mon contrat ?"
    ]

    static let unknown: AskAnswer = AskAnswer(
        text: "J'ai pas compris. Je sais répondre sur tes heures, ton argent, tes prochains créneaux, tes congés notés et ton contrat.",
        basis: nil, understood: false)

    static func answer(_ question: String, facts: AppFacts, now: Date, calendar: Calendar, money: (Double) -> String) -> AskAnswer {
        let words: [String] = DonneesText.words(question)
        if words.isEmpty { return unknown }
        let folded: String = words.joined(separator: " ")

        if folded.contains("c est quoi") || folded.contains("ca veut dire") || DonneesText.hasStem(words, ["definition"]) {
            guard let term = Glossary.find(in: question) else { return unknown }
            return AskAnswer(text: term.text, basis: "Lexique : \(term.title)", understood: true)
        }
        let asksWhen: Bool = words.contains("quand") || words.contains("prochain") || words.contains("prochaine") || folded.contains("quelle heure")
        if DonneesText.hasStem(words, ["contrat"]) { return contract(facts: facts, now: now, calendar: calendar) }
        if DonneesText.hasStem(words, ["conge", "vacance"]) { return leaves(words, facts: facts, now: now, calendar: calendar) }
        let past: Bool = words.contains("ai") || words.contains("etais")
        if DonneesText.hasStem(words, ["gagn", "salaire", "brut", "argent", "thune", "paye", "paie", "touch"]) {
            // La date de paie n'est pas une donnée que je connais.
            if asksWhen { return unknown }
            return earned(words, facts: facts, now: now, calendar: calendar, money: money)
        }
        if words.contains("combien"), let index = DonneesText.weekdays.firstIndex(where: { words.contains($0) || words.contains($0 + "s") }),
           folded.contains("combien de \(DonneesText.weekdays[index])") {
            return weekdayCount(index, words, facts: facts, now: now, calendar: calendar)
        }
        let topic: Bool = DonneesText.hasStem(words, ["boss", "travail", "taf", "boulot", "cours", "fac", "etudi", "revis", "fini", "termin", "commenc"])
        if words.contains("combien") || (words.contains("heures") && !asksWhen) || (past && topic) {
            // « Combien j'ai mangé » : aucun mot connu, donc pas de réponse à côté.
            if !topic && !words.contains("heures") { return unknown }
            return hours(words, facts: facts, now: now, calendar: calendar)
        }
        if topic || (asksWhen && words.contains("creneau")) {
            return planning(words, facts: facts, now: now, calendar: calendar)
        }
        return unknown
    }

    static func activity(_ words: [String]) -> ActivityType {
        return words.contains("cours") || words.contains("fac") || DonneesText.hasStem(words, ["etudi", "revis", "ecole", "lycee"]) ? .education : .work
    }

    // MARK: Périodes

    /// Nil si la question ne nomme aucune période.
    static func period(_ words: [String], now: Date, calendar: Calendar) -> AskPeriod? {
        let text: String = " " + words.joined(separator: " ") + " "
        let isLast: Bool = text.contains(" dernier") || text.contains(" passe")
        if text.contains(" avant hier ") {
            let day: Date = calendar.date(byAdding: .day, value: -2, to: now) ?? now
            return AskPeriod(interval: FactPeriods.day(day, calendar: calendar), label: "avant-hier")
        }
        if text.contains(" hier ") {
            let day: Date = calendar.date(byAdding: .day, value: -1, to: now) ?? now
            return AskPeriod(interval: FactPeriods.day(day, calendar: calendar), label: "hier")
        }
        if text.contains(" aujourd hui ") { return AskPeriod(interval: FactPeriods.day(now, calendar: calendar), label: "aujourd'hui") }
        if text.contains(" semaine") {
            return isLast ? AskPeriod(interval: FactPeriods.week(now, calendar: calendar, offset: -1), label: "la semaine dernière")
                          : AskPeriod(interval: FactPeriods.week(now, calendar: calendar), label: "cette semaine")
        }
        let year: Int? = words.compactMap { Int($0) }.first(where: { $0 >= 2000 && $0 < 2100 })
        if let index = DonneesText.months.firstIndex(where: { words.contains(DonneesText.fold($0)) }) {
            let current: DateComponents = calendar.dateComponents([.year, .month], from: now)
            var c: DateComponents = DateComponents()
            c.year = year ?? ((current.year ?? 2026) - (index + 1 > (current.month ?? 1) ? 1 : 0))
            c.month = index + 1
            c.day = 1
            let first: Date = calendar.date(from: c) ?? now
            return AskPeriod(interval: FactPeriods.month(first, calendar: calendar), label: "en \(DonneesText.months[index]) \(c.year ?? 0)")
        }
        if text.contains(" mois ") {
            return isLast ? AskPeriod(interval: FactPeriods.month(now, calendar: calendar, offset: -1), label: "le mois dernier")
                          : AskPeriod(interval: FactPeriods.month(now, calendar: calendar), label: "ce mois-ci")
        }
        if let year = year {
            let first: Date = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? now
            return AskPeriod(interval: FactPeriods.year(first, calendar: calendar), label: "en \(year)")
        }
        if text.contains(" annee ") || text.contains(" an ") {
            return isLast ? AskPeriod(interval: FactPeriods.year(now, calendar: calendar, offset: -1), label: "l'année dernière")
                          : AskPeriod(interval: FactPeriods.year(now, calendar: calendar), label: "cette année")
        }
        if let day = DonneesText.weekdayDate(words, now: now, calendar: calendar, future: false) {
            return AskPeriod(interval: FactPeriods.day(day, calendar: calendar), label: DonneesText.day(day, calendar: calendar))
        }
        return nil
    }

    private static func defaultPeriod(_ words: [String], now: Date, calendar: Calendar) -> AskPeriod {
        return period(words, now: now, calendar: calendar)
            ?? AskPeriod(interval: FactPeriods.month(now, calendar: calendar), label: "ce mois-ci")
    }

    // MARK: Réponses

    private static func hours(_ words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> AskAnswer {
        let kind: ActivityType = activity(words)
        let p: AskPeriod = defaultPeriod(words, now: now, calendar: calendar)
        let count: Int = facts.sessions.filter { $0.activity == kind && $0.start >= p.interval.start && $0.start < p.interval.end }.count
        let what: String = kind == .work ? "taf" : "cours"
        if count == 0 { return AskAnswer(text: "J'ai aucune heure de \(what) notée \(p.label).", basis: nil, understood: true) }
        let minutes: Int = facts.minutes(in: p.interval, activity: kind, now: now, calendar: calendar)
        return AskAnswer(text: "\(Formatting.duration(minutes: minutes)) de \(what) \(p.label).",
                         basis: "Calculé sur \(DonneesText.plural(count, "session", "sessions")), base : \(facts.base.title.lowercased()).", understood: true)
    }

    private static func earned(_ words: [String], facts: AppFacts, now: Date, calendar: Calendar, money: (Double) -> String) -> AskAnswer {
        let p: AskPeriod = defaultPeriod(words, now: now, calendar: calendar)
        let count: Int = facts.sessions.filter { $0.activity == .work && $0.start >= p.interval.start && $0.start < p.interval.end }.count
        if count == 0 { return AskAnswer(text: "J'ai aucune heure de taf notée \(p.label), donc rien à estimer.", basis: nil, understood: true) }
        guard let gross = facts.grossEstimate(in: p.interval, now: now, calendar: calendar) else {
            return AskAnswer(text: "Je connais pas ton taux horaire. Ajoute-le dans ton contrat et je te réponds.", basis: nil, understood: true)
        }
        return AskAnswer(text: "Environ \(money(gross)) brut \(p.label).",
                         basis: "Estimation sur tes heures notées, sans majoration ni prime. Ta fiche de paie fait foi.", understood: true)
    }

    private static func weekdayCount(_ index: Int, _ words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> AskAnswer {
        let others: [String] = words.filter { $0 != DonneesText.weekdays[index] && $0 != DonneesText.weekdays[index] + "s" }
        let p: AskPeriod = period(others, now: now, calendar: calendar)
            ?? AskPeriod(interval: FactPeriods.year(now, calendar: calendar), label: "cette année")
        let days: Set<Date> = Set(facts.sessions
            .filter { $0.activity == .work && $0.start >= p.interval.start && $0.start < p.interval.end }
            .map { calendar.startOfDay(for: $0.start) }
            .filter { calendar.component(.weekday, from: $0) == index + 1 })
        let name: String = DonneesText.weekdays[index]
        return AskAnswer(text: "\(DonneesText.plural(days.count, "\(name) travaillé", "\(name)s travaillés")) \(p.label).",
                         basis: "Jours où au moins une session de taf a commencé.", understood: true)
    }

    private static func planning(_ words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> AskAnswer {
        let isStudy: Bool = activity(words) == .education
        let kind: ActivityType = isStudy ? .education : .work
        let what: String = isStudy ? "cours" : "taf"
        var day: Date? = nil
        if words.contains("demain") { day = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) }
        else if words.contains("aujourd") || words.contains("soir") { day = calendar.startOfDay(for: now) }
        else { day = DonneesText.weekdayDate(words, now: now, calendar: calendar, future: true) }
        if let day = day {
            let interval: DateInterval = FactPeriods.day(day, calendar: calendar)
            let list: [ShiftFact] = facts.shifts.filter { $0.activity == kind && $0.start >= interval.start && $0.start < interval.end }
            let name: String = DonneesText.day(day, calendar: calendar)
            if list.isEmpty { return AskAnswer(text: "Rien de prévu en \(what) \(name).", basis: "D'après ton planning dans l'app.", understood: true) }
            let spans: String = list.map { span($0, calendar: calendar) }.joined(separator: ", puis ")
            return AskAnswer(text: "\(String(name.prefix(1)).uppercased())\(String(name.dropFirst())) : \(spans).", basis: "D'après ton planning dans l'app.", understood: true)
        }
        if let current = facts.shifts.first(where: { $0.activity == kind && $0.start <= now && $0.end > now }), DonneesText.hasStem(words, ["fini", "termin"]) {
            return AskAnswer(text: "Tu finis à \(Formatting.clock(current.end, calendar: calendar)).", basis: "D'après ton planning dans l'app.", understood: true)
        }
        guard let next = facts.nextShift(after: now, activity: kind) else {
            return AskAnswer(text: "J'ai aucun créneau de \(what) à venir.", basis: "Ajoute ton planning pour que je puisse répondre.", understood: true)
        }
        return AskAnswer(text: "Ton prochain créneau de \(what) : \(DonneesText.day(next.start, calendar: calendar)), \(span(next, calendar: calendar)).",
                         basis: "D'après ton planning dans l'app.", understood: true)
    }

    private static func span(_ s: ShiftFact, calendar: Calendar) -> String {
        return "de \(Formatting.clock(s.start, calendar: calendar)) à \(Formatting.clock(s.end, calendar: calendar))"
    }

    private static func leaves(_ words: [String], facts: AppFacts, now: Date, calendar: Calendar) -> AskAnswer {
        let today: Date = calendar.startOfDay(for: now)
        if let next = facts.leaves.filter({ $0.endDay >= today }).min(by: { $0.startDay < $1.startDay }) {
            return AskAnswer(text: "Ton prochain congé noté : du \(DonneesText.day(next.startDay, calendar: calendar)) au \(DonneesText.day(next.endDay, calendar: calendar)).",
                             basis: "Pour ton solde, ouvre l'outil Congés.", understood: true)
        }
        return AskAnswer(text: "T'as aucun congé à venir noté.", basis: "Pour ton solde, ouvre l'outil Congés.", understood: true)
    }

    private static func contract(facts: AppFacts, now: Date, calendar: Calendar) -> AskAnswer {
        guard let c = facts.contract(on: now, calendar: calendar) else {
            return AskAnswer(text: "J'ai aucun contrat en cours noté.", basis: nil, understood: true)
        }
        guard let end = c.end else {
            return AskAnswer(text: "Ton contrat (\(c.kind.title)) n'a pas de date de fin notée.", basis: nil, understood: true)
        }
        let days: Int = SnapshotPlan.ageInDays(of: now, now: end, calendar: calendar)
        let year: Int = calendar.component(.year, from: end)
        let left: String = days <= 0 ? "c'est aujourd'hui" : "dans \(DonneesText.plural(days, "jour", "jours"))"
        return AskAnswer(text: "Ton contrat (\(c.kind.title)) finit le \(DonneesText.day(end, calendar: calendar)) \(year), \(left).", basis: nil, understood: true)
    }
}
