import Foundation

/// Ce que l'app sait de ton argent : le prix du trajet, tes objectifs, tes frais.
struct Purse {
    var travel: ArgentTravelData = ArgentTravelData()
    var goals: [ArgentGoal] = []
    var expenses: [ArgentExpense] = []
    var tips: [Tip] = []
}

/// « Combien me coûte mon trajet ? », « combien j'ai mis de côté ? » : le chiffre quand l'app l'a. Nil sinon : une autre réponse ouvre la fonction. Pur.
struct AskPurse {
    let words: [String]
    let folded: String
    let purse: Purse
    let facts: AppFacts
    let now: Date
    let calendar: Calendar
    let money: (Double) -> String

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func euros(_ cents: Int) -> String { return money(Double(cents) / 100) }
    private func reply(_ text: String, _ basis: String?, _ moduleID: String) -> AskAnswer { return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID) }
    private var month: DateInterval { return FactPeriods.month(now, calendar: calendar) }

    func answer() -> AskAnswer? { return trip() ?? tipped() ?? saved() ?? spent() ?? bestWeekday() ?? bestMonth() }

    private func trip() -> AskAnswer? {
        guard has("trajet", "essence", "transport", "navigo"), has("coute", "cout", "depens", "prix") || says("me revient") else { return nil }
        let days: Int = Set(facts.sessions.filter { $0.activity == .work && month.contains($0.start) }.map { calendar.startOfDay(for: $0.start) }).count
        guard let total = ArgentTravel.monthlyCents(purse.travel, days: days) else { return nil }
        switch purse.travel.mode {
        case .car:
            guard let one = ArgentTravel.roundTripCents(purse.travel) else { return nil }
            let sum: String = days > 0 ? " \(euros(total)) ce mois-ci, pour \(DonneesText.plural(days, "jour", "jours"))." : ""
            return reply("\(euros(one)) l'aller-retour.\(sum)", "Estimation, d'après ta distance et ton prix au km.", "travel_cost")
        case .transit: return reply("\(euros(total)) par mois.", purse.travel.refundCents > 0 ? "Remboursement déduit." : nil, "travel_cost")
        case .bike, .walk: return purse.travel.oneWayKm > 0 ? reply("Rien, \(purse.travel.mode == .bike ? "à vélo" : "à pied").", nil, "travel_cost") : nil
        }
    }

    static func isPayWithTips(_ folded: String) -> Bool {
        return !DonneesText.matches("\\b(?:gagn|touch|pay)\\w*.* (?:avec|plus|et|dont) (?:les |mes |le |mon )?(?:pourboires?|tips)\\b|\\b(?:pourboires?|tips) (?:compris|inclus)\\b", in: folded).isEmpty
    }

    /// « Combien de pourboires ce mois-ci ? », « mon meilleur jour de pourboires ».
    private func tipped() -> AskAnswer? {
        guard has("pourboire") || words.contains("tips"), !purse.tips.isEmpty else { return nil }
        if has("meilleur") || says("le plus") {
            let days: [Int?] = Tips.byWeekday(Tips.shifts(purse.tips, facts: facts, now: now), calendar: calendar)
            guard let best = Tips.bestDay(days), let cents = days[best] else { return reply("Pas encore assez de services pour comparer.", nil, "tips") }
            return reply("Le \(DonneesText.weekdays[(best + 1) % 7]), \(euros(cents)) de l'heure.", "D'après tes pourboires notés.", "tips")
        }

        // « Combien j'ai touché avec les pourboires ? » : la paie, et eux à côté.
        if AskPurse.isPayWithTips(folded) { return nil }
        guard words.contains("combien") || has("total") || folded == "mes pourboires" || folded == "mes tips" else { return nil }
        let period: AskPeriod = AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: month, label: "ce mois-ci")
        let total: Int = Tips.total(purse.tips, in: period.interval)
        return reply(total == 0 ? "Rien de noté \(period.label)." : "\(euros(total)) \(period.label).", "D'après tes pourboires notés.", "tips")
    }

    private func saved() -> AskAnswer? {
        let asksDate: Bool = says("assez pour", "assez d argent pour", "assez de sous pour") && has("quand")
        let asksTotal: Bool = says("mis de cote", "mes economies", "mon epargne", "de cote") && has("combien", "economi", "epargn") && !says("mettre de cote")
        guard asksDate || asksTotal, !purse.goals.isEmpty else { return nil }
        let named: ArgentGoal? = purse.goals.first { (goal: ArgentGoal) -> Bool in
            DonneesText.words(goal.name).contains { $0.count > 2 && words.contains($0) }
        }
        if asksDate {
            // Un objectif jamais noté n'a pas de date : on ne répond pas sur un autre.
            guard let goal = named else { return nil }
            if goal.isReached { return reply("Tu l'as déjà : \(euros(goal.savedCents)) pour \(goal.name).", nil, "savings") }
            guard let date = ArgentSavings.reachDate(goal: goal, now: now, calendar: calendar) else { return reply("Il manque \(euros(goal.remainingCents)) pour \(goal.name).", nil, "savings") }
            return reply("\(DonneesText.capitalized(ArgentPeriod.monthTitle(date, calendar: calendar))), à \(euros(goal.monthlyCents)) par mois.", "Il manque \(euros(goal.remainingCents)) pour \(goal.name).", "savings")
        }
        if let goal = named ?? (purse.goals.count == 1 ? purse.goals.first : nil) { return reply("\(euros(goal.savedCents)) sur \(euros(goal.targetCents)) pour \(goal.name).", nil, "savings") }
        return reply("\(euros(purse.goals.reduce(0) { $0 + $1.savedCents })) en tout.", purse.goals.prefix(4).map { "\($0.name) : \(euros($0.savedCents))" }.joined(separator: ", ") + ".", "savings")
    }

    private func spent() -> AskAnswer? {
        let noted: Set<String> = Set(purse.expenses.map { $0.category })
        // « En bouffe » : les repas.
        let meant: String? = words.lazy.compactMap { QuickWish.category(naming: $0) }.first { noted.contains($0) }
        let kind: String? = meant ?? noted.sorted().first { (name: String) -> Bool in
            DonneesText.words(name).contains { (part: String) -> Bool in part.count > 3 && words.contains { $0 == part || $0 + "s" == part || $0 == part + "s" } }
        }
        guard !purse.expenses.isEmpty, !has("peux", "pourrai"), has("depens") && has("combien", "total") || says("mes frais", "de frais") && has("combien", "total") || kind != nil && has("coute", "cout") else { return nil }
        let period: AskPeriod = AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: month, label: "ce mois-ci")
        let list: [ArgentExpense] = purse.expenses.filter { $0.date >= period.interval.start && $0.date < period.interval.end && (kind == nil || $0.category == kind) }
        let what: String = kind.map { " en \($0.lowercased())" } ?? ""
        if list.isEmpty { return reply("Rien de noté\(what) \(period.label).", nil, "expenses") }
        return reply("\(euros(list.reduce(0) { $0 + $1.ownCents }))\(what) \(period.label).", DonneesText.plural(list.count, "frais noté", "frais notés") + ".", "expenses")
    }

    /// « Le mois où j'ai le plus gagné » : sur un an, au taux de chaque mois.
    private func bestMonth() -> AskAnswer? {
        guard words.contains("mois") && says("le plus", "le mieux", "meilleur mois", "plus gros mois") || says("plus grosse paie", "plus grosse paye", "meilleure paie", "meilleure paye", "plus gros salaire", "meilleur salaire"), has("gagn", "touch", "paye", "paie", "salaire") else { return nil }
        // « En 2026 » : les douze mois de cette année-là.
        let span: AskPeriod? = AskRules.namedSpan(words, now: now, calendar: calendar)
        let earned: [(month: DateInterval, gross: Double)] = (0..<24).compactMap { (back: Int) -> (month: DateInterval, gross: Double)? in
            let month: DateInterval = FactPeriods.month(now, calendar: calendar, offset: -back)
            guard span.map({ month.start >= $0.interval.start && month.start < $0.interval.end }) ?? (back < 12) else { return nil }
            return facts.grossEstimate(in: month, now: now, calendar: calendar).map { (month: month, gross: $0) }
        }.filter { $0.gross > 0 }
        guard let best = earned.max(by: { $0.gross < $1.gross }) else { return span.map { reply("J'ai aucune heure de taf notée \($0.label).", nil, "") } }
        return reply("\(DonneesText.capitalized(ArgentPeriod.monthTitle(best.month.start, calendar: calendar))) : environ \(money(best.gross.rounded())) brut.",
                     earned.count > 1 ? "Sur \(DonneesText.plural(earned.count, "mois travaillé", "mois travaillés")), \(facts.rateNote)." : "\(DonneesText.capitalized(facts.rateNote)).", "recaps")
    }

    /// « Quel jour je gagne le plus ? » : le jour de la semaine où tu fais le plus d'heures, en brut.
    private func bestWeekday() -> AskAnswer? {
        guard says("quel jour"), says("le plus", "le mieux"), has("gagn", "rapport", "paye", "paie") else { return nil }
        let from: Date = calendar.date(byAdding: .day, value: -56, to: calendar.startOfDay(for: now)) ?? now
        var minutes: [Int: Int] = [:]
        // Un dimanche majoré peut battre un samedi plus long.
        var earned: [Int: Double] = [:]
        var days: [Int: Set<Date>] = [:]
        for one in facts.sessions where one.activity == .work && one.start >= from {
            guard let end = one.end else { continue }
            let weekday: Int = calendar.component(.weekday, from: one.start)
            minutes[weekday, default: 0] += Int(end.timeIntervalSince(one.start) / 60)
            let shift: ShiftFact = ShiftFact(start: one.start, end: end, placeID: one.placeID)
            earned[weekday, default: 0] += facts.gross(of: [shift], isAlone: true, now: now, calendar: calendar) ?? 0
            days[weekday, default: []].insert(calendar.startOfDay(for: one.start))
        }
        let average: [(weekday: Int, minutes: Int, gross: Double)] = minutes.map { (key: Int, value: Int) -> (weekday: Int, minutes: Int, gross: Double) in
            let count: Int = max(1, days[key]?.count ?? 1)
            return (weekday: key, minutes: value / count, gross: ((earned[key] ?? 0) / Double(count)).rounded())
        }
        guard average.count > 1, let best = average.max(by: { $0.gross == $1.gross ? $0.weekday > $1.weekday : $0.gross < $1.gross }), best.gross > 0 else { return nil }
        return reply("Le \(DonneesText.weekdays[best.weekday - 1]) : environ \(money(best.gross)) brut.",
                     "\(Formatting.duration(minutes: best.minutes)) en moyenne sur 8 semaines, \(facts.rateNote).", "self_compare")
    }
}
