import Foundation

/// CDD, saison et paie qui n'arrive pas : rompre, revenir l'an prochain, être logé, réclamer.
/// Service-public, Légifrance, Urssaf et France Travail, lus le 26 décembre 2026. Pur.
struct AskSeason {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar
    let money: (Double) -> String

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func sheet(_ id: String) -> ContratSource {
        return ContratSource(title: "service-public \(id)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/\(id)")
    }
    private func law(_ article: String, _ id: String) -> ContratSource {
        return ContratSource(title: "article \(article)", url: "https://www.legifrance.gouv.fr/codes/article_lc/\(id)")
    }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", message: WorkMessageKind? = nil, source: ContratSource? = nil) -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, message: message, source: source)
    }

    private var contract: ContractFact? { return facts.contract(on: now, calendar: calendar) }
    private var isSeason: Bool { return has("saison") || contract?.kind == .saisonnier }
    private var isFixedTerm: Bool { return words.contains("cdd") || isSeason || contract?.kind == .cdd }

    func answer() -> AskAnswer? {
        for one in [hidden, claimDelay, missingPay, breakUp, trial, bonus, comeBack, housing, movedDayOff, bigWeek] {
            if let found = one() { return found }
        }
        return nil
    }

    // MARK: La paie

    private func hidden() -> AskAnswer? {
        guard says("au black", "au noir", "pas declare", "pas declaree", "non declare", "non declaree"), !says("cafe", "chocolat") else { return nil }
        return reply("C'est interdit, et c'est à ton patron d'en répondre. Garde tes messages et tes heures.",
                     "Si ça se finit mal, tu peux demander 6 mois de salaire. À vérifier", "contract_journal", source: law("L8223-1", "LEGIARTI000029236635"))
    }

    private func claimDelay() -> AskAnswer? {
        guard has("reclam", "contest"), says("combien de temps", "jusqu a quand", "quel delai", "delai", "trop tard"), !has("banque") else { return nil }
        return reply("3 ans, à partir du jour où t'aurais dû être payé.", "6 mois pour un solde de tout compte que t'as signé. À vérifier", "work_messages", message: .pay, source: sheet("F2360"))
    }

    private func missingPay() -> AskAnswer? {
        let isMissing: Bool = says("pas eu ma paie", "pas eu mon salaire", "pas eu ma paye", "pas touche ma paie", "toujours pas ma paie")
            || (has("cheque", "virement", "salaire") && says("pas arrive", "pas arrivee", "pas recu", "jamais recu", "toujours pas"))
        // Le bulletin, c'est un papier : un autre message.
        if !isMissing || has("bulletin", "fiche") { return nil }
        return reply("Réclame par écrit, le message est prêt.", "T'as 3 ans pour le faire. À vérifier", "work_messages", message: .pay, source: sheet("F2308"))
    }

    // MARK: Le contrat

    private func breakUp() -> AskAnswer? {
        let leaves: Bool = has("partir", "quitter", "rompre", "arreter", "casser", "demission") && (says("avant la fin", "avant le terme") || words.contains("cdd") || has("saison"))
        guard leaves, isFixedTerm, words.contains("peux") || words.contains("puis") || words.contains("comment") || words.contains("droit") else { return nil }
        return reply("Oui, si ton patron est d'accord ou si t'as trouvé un CDI. Sinon, un CDD va au bout.", "Pendant la période d'essai, tu pars quand tu veux. À vérifier", "leaving_job", source: sheet("F40"))
    }

    private func trial() -> AskAnswer? {
        guard says("periode d essai"), isFixedTerm, contract?.trialEnd == nil || words.contains("cdd") || has("saison") else { return nil }
        return reply("Un jour par semaine de contrat, deux semaines au plus. Un mois si le contrat dépasse six mois.", "Rien si c'est pas écrit au contrat. À vérifier", "", source: sheet("F1643"))
    }

    private func bonus() -> AskAnswer? {
        guard isSeason else { return nil }
        let source: ContratSource = ContratSource(title: "Le travail saisonnier", url: "https://code.travail.gouv.fr/fiche-ministere-travail/le-travail-saisonnier")
        if has("precarite") || says("prime de fin de contrat", "indemnite de fin de contrat") {
            return reply("Non, pas en saisonnier, sauf si ta convention la prévoit.", "Tes congés pas pris sont payés. À vérifier", "leaving_job", source: source)
        }
        if has("touch", "gagn", "paye", "droit"), says("a la fin", "fin de saison", "fin de ma saison") {
            return reply("Ta dernière paie et tes congés pas pris, 10 % de ce que t'as gagné.", "Pas de prime de précarité, sauf convention. À vérifier", "leaving_job", source: source)
        }
        return nil
    }

    private func comeBack() -> AskAnswer? {
        let isNext: Bool = says("l an prochain", "l annee prochaine", "saison prochaine", "prochaine saison", "l ete prochain", "l hiver prochain")
        guard isNext, has("reprendre", "revenir", "reprend", "rappeler", "garder", "reembauch"), !has("cours", "lycee", "fac", "ecole") else { return nil }
        return reply("Seulement si ton contrat ou ta convention le dit, ou après deux saisons de suite dans certains métiers.", "Pas de nouvelle période d'essai pour le même poste. À vérifier", "",
                     source: ContratSource(title: "Emploi saisonnier, France Travail", url: "https://www.francetravail.fr/actualites/le-dossier/emplois-saisonniers/emploi-saisonnier-vos-droits.html"))
    }

    private func housing() -> AskAnswer? {
        guard has("loge", "logement", "loyer"), has("employeur", "patron", "boss", "taf", "saison", "boulot"), !has("reste", "combien d heures") else { return nil }
        return reply("Il peut te le compter, si c'est écrit. Gratuit, il apparaît quand même sur ta fiche.", "Environ 80 € par mois pour une pièce, au forfait 2026. À vérifier", "payslip_check",
                     source: ContratSource(title: "Avantages en nature, Urssaf", url: "https://www.urssaf.fr/accueil/employeur/cotisations/avantages-en-nature.html"))
    }

    private func movedDayOff() -> AskAnswer? {
        guard says("jour de repos", "jours de repos", "mon repos", "jour off"), has("change", "deplace", "annule", "saute", "supprime", "bouge"),
              says("a ete", "m a", "m ont", "on a", "ont", "la veille", "au dernier moment"), !words.contains("quand") else { return nil }
        return reply("On doit te prévenir 7 jours ouvrés avant, 3 au moins si un accord le prévoit. Sinon tu peux dire non.", "Temps partiel. À vérifier", "notice_check", source: sheet("F876"))
    }

    // MARK: Une grosse semaine

    /// « J'ai fait 45 h cette semaine, combien en plus ? » : les heures au-dessus du contrat, avec leur majoration.
    static func extra(done: Double, contract: Double, rate: Double) -> (hours: Double, euros: Double)? {
        let over: Double = done - contract
        if over <= 0 || contract <= 0 { return nil }
        // Temps partiel : +10 % jusqu'au dixième du contrat, +25 % jusqu'à 35 h. Au-delà, +25 % sur huit heures puis +50 %.
        let small: Double = contract < 35 ? min(over, contract / 10) : 0
        let middle: Double = contract < 35 ? max(0, min(done, 35) - contract - small) : 0
        let beyond: Double = max(0, done - max(35, contract))
        let first: Double = min(beyond, max(0, 43 - max(35, contract)))
        return (over, rate * (small * 1.1 + middle * 1.25 + first * 1.25 + (beyond - first) * 1.5))
    }

    private var saidHours: Double? {
        for (index, word) in words.enumerated() {
            if word.hasSuffix("h"), let value = Double(word.dropLast()) { return value }
            if index + 1 < words.count, ["h", "heures", "heure"].contains(words[index + 1]), let value = Double(word) { return value }
        }
        return nil
    }

    private func bigWeek() -> AskAnswer? {
        guard says("j ai fait", "j ai bosse", "j ai travaille"), says("cette semaine", "la semaine derniere", "semaine derniere"), has("plus", "sup", "majore"), has("combien", "paye", "gagn"),
              let done = saidHours, done >= 10, let own = contract, let rate = facts.hourlyGross(on: now, contract: own), let found = AskSeason.extra(done: done, contract: own.weeklyHours, rate: rate) else { return nil }
        let hours: String = Formatting.duration(minutes: Int((found.hours * 60).rounded()))
        return reply("\(hours) au-dessus de ton contrat, environ \(money(found.euros)) brut.", "Majorations de la loi, ta convention peut faire mieux. Estimation, à vérifier", "pay", source: sheet("F2391"))
    }
}
