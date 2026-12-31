import Foundation

/// « Je dois bosser combien pour 500 € ? » : les heures, et le jour où ton planning les a faites.
enum AskPrice {
    /// Un seul montant écrit avec sa devise.
    static func cents(in question: String) -> Int? {
        let found: [[String]] = DonneesText.matches("(\\d{1,3}(?:[ \u{00A0}\u{202F}]\\d{3})+|\\d{1,6})(?:[.,](\\d{1,2}))?\\s*(?:€|euros?\\b|balles\\b)", in: question.lowercased())
        guard found.count == 1, let one = found.first, one.count > 2 else { return nil }
        let whole: String = one[1].filter { $0.isNumber }
        let part: String = one[2].isEmpty ? "00" : one[2].padding(toLength: 2, withPad: "0", startingAt: 0)
        guard let units = Int(whole), let rest = Int(part) else { return nil }
        let cents: Int = units * 100 + rest
        return cents > 0 ? cents : nil
    }

    /// « Combien d'heures pour des chaussures à 120 » : un prix sans sa devise, au bout de la phrase.
    static func bare(_ folded: String) -> Int? {
        guard let found = DonneesText.matches("(?:combien d heures .*pour|veux acheter|veux m acheter|peux m acheter|peux acheter|peux me payer|peux m offrir|veux m offrir|veux me payer|assez pour|assez d argent pour|assez de sous pour|voudrais acheter|voudrais m acheter) .* a (\\d{2,5})$", in: folded).first, found.count > 1 else { return nil }
        return Int(found[1]).map { $0 * 100 }
    }

    /// « Je veux gagner 300 € de plus », « il me manque 50 euros » : une somme à aller chercher.
    static func isGoal(_ words: [String]) -> Bool {
        // « Partir en vacances avec 600 € » : la somme à avoir en poche.
        if words.contains("partir"), words.contains("avec") { return true }
        return words.contains("manque") || DonneesText.hasStem(words, ["gagner"]) && DonneesText.hasStem(words, ["veux", "voudrais", "aimerais", "besoin"])
    }

    /// `netRatio` en pour cent. Sans lui, le calcul se fait au brut et le dit. `isExtra` : en plus de ce qui est déjà au planning. `isMonthly` : à refaire chaque mois.
    static func answer(cents: Int, isExtra: Bool = false, isMonthly: Bool = false, facts: AppFacts, now: Date, calendar: Calendar, netRatio: Double?, money: (Double) -> String) -> AskAnswer {
        guard let contract = facts.contract(on: now, calendar: calendar), let rate = facts.hourlyGross(on: now, contract: contract), rate > 0 else {
            return AskAnswer(text: "Je connais pas ton taux horaire. Ajoute-le dans ton contrat et je te réponds.", basis: nil, understood: true)
        }
        let hourly: Int = Int((rate * (netRatio ?? 100)).rounded())
        guard let plan = PriceInHours.plan(cents: cents, netHourlyCents: hourly, shifts: facts.shifts, now: now) else { return AskRules.unknown }
        let basis: String = "Estimation au \(netRatio == nil ? "brut" : "net"), \(money(Double(hourly) / 100)) de l'heure."
        // « 24 h », pas « 23 h 59 ».
        func about(_ minutes: Int) -> String { return Formatting.duration(minutes: minutes < 60 ? minutes : (minutes + 4) / 5 * 5) }
        if isMonthly {
            return AskAnswer(text: "\(money(Double(cents) / 100)) par mois, c'est \(about(plan.minutes)) de taf, soit \(about(plan.minutes * 12 / 52)) par semaine.", basis: basis, understood: true, moduleID: "simulator")
        }
        if isExtra { return AskAnswer(text: "\(money(Double(cents) / 100)) de plus, c'est \(about(plan.minutes)) de taf en plus.", basis: basis, understood: true, moduleID: "simulator") }
        var text: String = "\(money(Double(cents) / 100)), c'est \(about(plan.minutes)) de taf."
        if let paidAt = plan.paidAt.map({ Date(timeIntervalSince1970: ($0.timeIntervalSince1970 / 300).rounded(.up) * 300) }) {
            text += " Avec ton planning, c'est fait \(DonneesText.day(paidAt, calendar: calendar)) à \(Formatting.clock(paidAt, calendar: calendar))."
        } else if !plan.slices.isEmpty {
            text += " Ton planning en couvre \(Formatting.duration(minutes: plan.minutes - plan.missingMinutes))."
        }
        return AskAnswer(text: text, basis: basis, understood: true)
    }
}
