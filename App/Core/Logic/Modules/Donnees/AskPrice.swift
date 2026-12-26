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
        guard let found = DonneesText.matches("combien d heures .*pour .* a (\\d{2,5})$", in: folded).first, found.count > 1 else { return nil }
        return Int(found[1]).map { $0 * 100 }
    }

    /// `netRatio` en pour cent. Sans lui, le calcul se fait au brut et le dit.
    static func answer(cents: Int, facts: AppFacts, now: Date, calendar: Calendar, netRatio: Double?, money: (Double) -> String) -> AskAnswer {
        guard let contract = facts.contract(on: now, calendar: calendar), let rate = facts.hourlyGross(on: now, contract: contract), rate > 0 else {
            return AskAnswer(text: "Je connais pas ton taux horaire. Ajoute-le dans ton contrat et je te réponds.", basis: nil, understood: true)
        }
        let hourly: Int = Int((rate * (netRatio ?? 100)).rounded())
        guard let plan = PriceInHours.plan(cents: cents, netHourlyCents: hourly, shifts: facts.shifts, now: now) else { return AskRules.unknown }
        let basis: String = "Estimation au \(netRatio == nil ? "brut" : "net"), \(money(Double(hourly) / 100)) de l'heure."
        var text: String = "\(money(Double(cents) / 100)), c'est \(Formatting.duration(minutes: plan.minutes)) de taf."
        if let paidAt = plan.paidAt {
            text += " Avec ton planning, c'est fait \(DonneesText.day(paidAt, calendar: calendar)) à \(Formatting.clock(paidAt, calendar: calendar))."
        } else if !plan.slices.isEmpty {
            text += " Ton planning en couvre \(Formatting.duration(minutes: plan.minutes - plan.missingMinutes))."
        }
        return AskAnswer(text: text, basis: basis, understood: true)
    }
}
