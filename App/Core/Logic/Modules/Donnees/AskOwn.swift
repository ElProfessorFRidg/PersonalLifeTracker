import Foundation

/// Tes objectifs d'épargne et tes contacts du taf, tels que tu les as notés. Rien de noté : la réponse générale prend la suite.
struct AskOwn {
    let words: [String]
    let folded: String
    let question: String
    let goals: [ArgentGoal]
    let contacts: [CTContact]
    let now: Date
    let calendar: Calendar
    let money: (Int) -> String

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }

    func answer() -> AskAnswer? { return pace() ?? person() ?? goal() }

    // MARK: Un rythme

    /// « Combien par mois pour 1000 € en juin ? » : sans rien avoir noté.
    private func pace() -> AskAnswer? {
        guard words.contains("combien"), says("par mois", "chaque mois", "tous les mois"), let price = GoalWish.read("objectif " + target, now: now, calendar: calendar),
              let monthly = GoalWish.perMonth(price.cents, by: price.by, now: now, calendar: calendar), let by = price.by else { return nil }
        return AskAnswer(text: "\(money(monthly)) par mois.", basis: "Pour \(money(price.cents)) \(AskOwn.until(by, calendar: calendar)).", understood: true, moduleID: "savings")
    }

    /// Ce qui suit « pour » ou « avoir » : « 1000 € en juin ».
    private var target: String {
        let text: String = question.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "(?i)\\b(?:par|chaque|tous les) mois\\b", with: " ", options: .regularExpression).replacingOccurrences(of: "?", with: " ")
        guard let found = DonneesText.matches("(?i)\\b(?:pour (?:avoir |arriver à |atteindre |mettre )?|avoir |arriver à |atteindre )(\\d.*)$", in: text).first else { return "" }
        return found[1].replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    // MARK: Tes objectifs

    private func goal() -> AskAnswer? {
        if goals.isEmpty { return nil }
        let isSavings: Bool = says("mis de cote", "mettre de cote", "de cote", "mes economies", "mon epargne", "economise", "epargne") || has("objectif")
        let isMissing: Bool = has("manque") || says("il me reste combien", "combien il me reste", "reste combien", "encore combien")
        let named: ArgentGoal? = goals.first { (one: ArgentGoal) -> Bool in
            let own: [String] = DonneesText.words(one.name).filter { $0.count > 2 && !["mon", "mes", "les", "objectif", "achat"].contains($0) }
            return own.contains { words.contains($0) }
        }
        if let one = named {
            guard isSavings || isMissing || says("assez pour", "assez d argent") else { return nil }
            return about(one)
        }
        // « Il me manque combien d'heures » ne parle pas d'argent.
        guard isSavings, words.contains("combien") || words.contains("ou") || has("avanc") || folded.hasPrefix("mon objectif") || folded.hasPrefix("mes objectifs") || says("mes economies", "mon epargne"),
              !has("heure", "loyer", "impot", "note", "moyenne"), !words.contains("dois"), !words.contains("faut") else { return nil }
        if goals.count == 1, let one = goals.first { return about(one) }
        let list: [ArgentGoal] = Array(goals.sorted { $0.savedCents > $1.savedCents }.prefix(4))
        let bars: [AskBar] = list.map { AskBar(label: String($0.name.prefix(9)), spoken: $0.name, value: Double($0.savedCents), text: money($0.savedCents)) }
        let saved: Int = goals.reduce(0) { $0 + $1.savedCents }
        return AskAnswer(text: saved == 0 ? "Rien pour l'instant, \(goals.count) objectifs notés." : "\(money(saved)) de côté, pour \(goals.count) objectifs.",
                         basis: nil, understood: true, moduleID: "savings", bars: saved == 0 ? [] : bars)
    }

    private func about(_ goal: ArgentGoal) -> AskAnswer {
        func reply(_ text: String, _ basis: String?) -> AskAnswer { return AskAnswer(text: text, basis: basis, understood: true, moduleID: "savings") }
        if goal.isReached { return reply("\(goal.name) : c'est bon, \(money(goal.savedCents)) de côté.", nil) }
        let state: String = goal.savedCents == 0 ? "\(goal.name) : \(money(goal.targetCents)) à mettre de côté." : "\(goal.name) : \(money(goal.savedCents)) sur \(money(goal.targetCents)). Encore \(money(goal.remainingCents))."
        if let monthly = GoalWish.perMonth(goal.remainingCents, by: goal.targetDate, now: now, calendar: calendar), let by = goal.targetDate {
            return reply(state, "\(money(monthly)) par mois et t'y es \(AskOwn.until(by, calendar: calendar)).")
        }
        if let date = ArgentSavings.reachDate(goal: goal, now: now, calendar: calendar) {
            return reply(state, "À \(money(goal.monthlyCents)) par mois, c'est bon en \(DonneesText.months[calendar.component(.month, from: date) - 1]) \(calendar.component(.year, from: date)).")
        }
        return reply(state, nil)
    }

    private static func until(_ date: Date, calendar: Calendar) -> String {
        let day: Int = calendar.component(.day, from: date)
        return "le \(day == 1 ? "1er" : "\(day)") \(DonneesText.months[calendar.component(.month, from: date) - 1])"
    }

    // MARK: Tes contacts

    /// « Le numéro de Karim », « qui est mon chef », « appelle Léa ».
    private func person() -> AskAnswer? {
        if contacts.isEmpty, words.count <= 8, says("qui est mon", "qui est ma", "c est qui mon", "c est qui ma", "comment s appelle mon", "comment s appelle ma", "s appelle comment"), has("chef", "patron", "manager", "responsable", "gerant", "directeur", "directrice") {
            return AskAnswer(text: "Dis « mon chef s'appelle Karim », je m'en souviens.", basis: nil, understood: true, moduleID: "work_contacts", example: "mon chef s'appelle Karim")
        }
        if contacts.isEmpty || words.count > 8 { return nil }
        let asksNumber: Bool = has("numero", "telephone") || words.contains("tel") || words.contains("num") || ["appelle", "appeler", "joindre", "contacte", "contacter"].contains(words.first ?? "")
        let asksName: Bool = says("qui est mon", "qui est ma", "c est qui mon", "c est qui ma", "comment s appelle mon", "comment s appelle ma", "s appelle comment", "comment il s appelle", "comment elle s appelle")
        guard asksNumber || asksName, !words.contains(where: { Int($0) != nil }) else { return nil }
        let role: String? = has("chef", "patron", "manager", "manageu", "responsable", "gerant", "directeur", "directrice") || words.contains("boss") ? "Responsable" : (words.contains("rh") || words.contains("drh") ? "RH" : nil)
        let named: [CTContact] = contacts.filter { (one: CTContact) -> Bool in DonneesText.words(one.name).contains { $0.count > 2 && words.contains($0) } }
        let found: [CTContact] = named.isEmpty ? contacts.filter { role != nil && $0.role == role } : named
        guard let one = found.first else { return nil }
        if found.count > 1 { return AskAnswer(text: DonneesText.joined(found.map { $0.name }) + ".", basis: nil, understood: true, moduleID: "work_contacts") }
        let isNameless: Bool = one.name == one.role
        if asksName && isNameless { return AskAnswer(text: "Dis-moi son nom, « mon chef s'appelle Karim ».", basis: nil, understood: true, moduleID: "work_contacts") }
        if one.phone.isEmpty { return AskAnswer(text: asksName ? "\(one.name)." : "J'ai pas son numéro. Dis « numéro de \(one.name) 06… ».", basis: nil, understood: true, moduleID: "work_contacts") }
        return AskAnswer(text: "\(one.name) : \(one.phone)", basis: nil, understood: true, moduleID: "work_contacts", phone: ContratDocs.dialable(one.phone))
    }
}
