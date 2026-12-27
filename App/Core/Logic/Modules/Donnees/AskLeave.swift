import Foundation

/// « Il me reste combien de congés ? », « je pose mes congés quand ? » : le solde et la meilleure date. Pur.
struct AskLeave {
    /// « 8 jours ». Nil sans contrat, ou outil Congés coupé.
    let remaining: String?
    /// Cherché seulement si la question le demande.
    let ideas: () -> [LeaveIdea]

    /// Nil : la question porte sur les congés déjà notés.
    func answer(_ words: [String], calendar: Calendar) -> AskAnswer? {
        guard let remaining = remaining, !words.contains("pris") else { return nil }
        let isBest: Bool = DonneesText.hasStem(words, ["pose", "prendre", "prends"])
            && (words.contains("quand") || DonneesText.hasStem(words, ["meilleur", "moment", "conseil", "date"]))
        if isBest {
            let found: LeaveIdea? = ideas().max { Double($0.restDays) / Double($0.cost) < Double($1.restDays) / Double($1.cost) }
            guard let idea = found else {
                return AskAnswer(text: "Aucune date ne sort du lot pour l'instant.", basis: "Il te reste \(remaining).", understood: true)
            }
            let isOne: Bool = calendar.isDate(idea.start, inSameDayAs: idea.end)
            let span: String = isOne ? "le \(DonneesText.day(idea.start, calendar: calendar))"
                : "du \(DonneesText.day(idea.start, calendar: calendar)) au \(DonneesText.day(idea.end, calendar: calendar))"
            return AskAnswer(text: "Pose \(span) : \(idea.restDays) jours de repos pour \(DonneesText.plural(idea.cost, "jour posé", "jours posés")).",
                             basis: "D'après ton planning et tes habitudes. Il te reste \(remaining).", understood: true)
        }
        let isBalance: Bool = DonneesText.hasStem(words, ["solde", "reste"]) || (words.contains("combien") && !words.contains("avant") && !words.contains("quand"))
        return isBalance ? AskAnswer(text: "Il te reste \(remaining) de congés.", basis: "Estimation, à comparer à ta fiche de paie.", understood: true) : nil
    }
}
