import Foundation

/// Ce qui change avant 18 ans, et ce qu'un premier taf fait demander : pause, dimanche, charges, colo, Cesu. Pur.
struct AskYoung {
    let words: [String]
    let folded: String
    let birth: Date?
    let now: Date
    let calendar: Calendar

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func law(_ article: String, _ id: String) -> ContratSource {
        return ContratSource(title: article, url: "https://www.legifrance.gouv.fr/codes/article_lc/" + id)
    }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", sheet: String? = nil, law: ContratSource? = nil) -> AskAnswer {
        let known: ContratSource? = sheet.map { ContratSource(title: "service-public \($0)", url: AskRights.site + $0) } ?? law
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, source: known)
    }

    private var asksRight: Bool { return says("je peux", "on peut", "peut on", "est ce que je peux", "il peut", "ils peuvent") || has("droit", "interdit", "autoris", "legal", "oblige", "obligatoire") }

    /// Nil : on sait pas.
    private var isMinor: Bool? {
        if has("mineur") { return true }
        for index in words.indices.dropLast() where words[index + 1] == "ans" {
            if let years = Int(words[index]), (13...99).contains(years) { return years < 18 }
        }
        return JobPerks.age(birth: birth, on: now, calendar: calendar).map { $0 < 18 }
    }

    func answer() -> AskAnswer? {
        for one in [parents, wagesToParents, myPause, sundays, holidays, bar, loads, summerJob, camp, cesu] {
            if let found = one() { return found }
        }
        return nil
    }

    /// « Mes parents doivent signer ? »
    private func parents() -> AskAnswer? {
        guard has("parent", "mere", "pere"), has("sign", "autoris", "accord") else { return nil }
        if isMinor == false { return reply("Non, à 18 ans tu signes seul ton contrat.") }
        return reply("Oui, avant 18 ans il faut leur accord.", "À vérifier", "age_rules", sheet: "F1649")
    }

    /// « Mon salaire va à mes parents ? »
    private func wagesToParents() -> AskAnswer? {
        guard has("parent", "mere", "pere"), has("salaire", "paie", "paye", "argent"), says("va a", "vont a", "prendre", "prennent", "garder", "gardent", "a mes parents", "pour mes parents"), !has("dois", "doivent", "impot", "declar") else { return nil }
        return reply("Il est à toi, même avant 18 ans.", "À vérifier", law: law("Code civil, 386-4", "LEGIARTI000031322935"))
    }

    /// « Ma pause, c'est combien ? » : la règle. « J'ai pris combien de pause ? » compte les tiennes.
    private func myPause() -> AskAnswer? {
        guard says("ma pause", "mes pauses", "la pause", "de pause"), words.contains("combien"), !words.contains("pris"), !words.contains("fait"), !has("hier", "semaine", "mois", "aujourd", "paye", "retir", "enlev", "rest", "encore") else { return nil }
        let young: String = "30 minutes au moins, dès 4 h 30 de taf."
        if isMinor == true { return reply(young, "À vérifier", "breaks", sheet: "F2216") }
        return reply("20 minutes au moins, dès 6 h de taf.", isMinor == nil ? "Avant 18 ans : 30 minutes dès 4 h 30. À vérifier" : "À vérifier", "breaks", sheet: "F18205")
    }

    /// « Je peux bosser le dimanche ? » : une règle. « Je peux bosser dimanche ? » regarde ton planning.
    private func sundays() -> AskAnswer? {
        guard asksRight, says("le dimanche", "les dimanches", "un dimanche"), has("boss", "travail", "taf", "oblig"), !words.contains("combien"), !has("pay", "major", "double", "refus") else { return nil }
        if isMinor == true { return reply("Seulement dans certains métiers : resto, hôtel, boulangerie, fleuriste…", "Avec deux jours de repos de suite. À vérifier", "age_rules", sheet: "F2216") }
        return reply("Oui, si ta boîte a le droit d'ouvrir ce jour-là.", "La loi n'impose pas de majoration, ta convention parfois. À vérifier", "holiday_outlook", sheet: "F13887")
    }

    /// « Je peux bosser un jour férié ? » : avant 18 ans seulement, sinon le planning et la paie répondent déjà.
    private func holidays() -> AskAnswer? {
        guard asksRight, has("ferie"), has("boss", "travail", "taf"), isMinor == true else { return nil }
        return reply("Non, sauf dans certains métiers : resto, hôtel, boulangerie, commerce alimentaire…", "Avant 18 ans. À vérifier", "age_rules", sheet: "F2216")
    }

    /// « Je peux servir de l'alcool ? »
    private func bar() -> AskAnswer? {
        guard asksRight, has("alcool", "biere", "cocktail") || says("au bar", "derriere le bar", "dans un bar"), has("serv", "boss", "travail", "vend"), isMinor == true else { return nil }
        return reply("Pas au service du bar.", "Avant 18 ans, sauf café de la famille ou lieu agréé. À vérifier", "age_rules", law: law("Code du travail, L4153-6", "LEGIARTI000037386006"))
    }

    /// « Je peux porter des charges lourdes ? »
    private func loads() -> AskAnswer? {
        guard asksRight || has("combien", "max"), has("porter", "charge", "soulever"), has("lourd", "kg", "kilo", "poids"), !has("sociale", "cotis") else { return nil }
        if isMinor == true {
            return reply("20 kg au plus pour un garçon, 10 kg pour une fille.", "À 16 et 17 ans. Au-delà d'un cinquième de ton poids, il faut l'avis du médecin. À vérifier", "age_rules", law: law("Code du travail, D4153-39", "LEGIARTI000018532632"))
        }
        return reply("55 kg au plus pour un homme, 25 kg pour une femme.", isMinor == nil ? "Avant 18 ans : 20 et 10 kg. À vérifier" : "Au-delà de 55 kg, le médecin du travail décide. À vérifier", law: law("Code du travail, R4541-9", "LEGIARTI000018528889"))
    }

    /// « Je peux faire un job d'été ? »
    private func summerJob() -> AskAnswer? {
        guard says("job d ete", "boulot d ete", "taf d ete", "travail d ete", "job saisonnier"), !has("combien", "gagn", "impot", "declar", "trouv", "cherch", "prime", "chomage"), isMinor != false else { return nil }
        let years: Int? = words.indices.dropLast().first(where: { words[$0 + 1] == "ans" }).flatMap { Int(words[$0]) } ?? JobPerks.age(birth: birth, on: now, calendar: calendar)
        if let years = years, years < 14 { return reply("Pas avant 14 ans.", "À vérifier", "age_rules", sheet: "F1649") }
        if let years = years, years < 16 { return reply("Oui, la moitié des vacances au plus.", "Avec l'accord de tes parents et de l'inspection du travail. À vérifier", "age_rules", sheet: "F1649") }
        return reply("Oui, dès 16 ans, avec l'accord de tes parents.", "À 14 et 15 ans : la moitié des vacances au plus. À vérifier", "age_rules", sheet: "F1649")
    }

    /// « Animateur, combien je gagne ? », « contrat d'engagement éducatif » : payé à la journée.
    private func camp() -> AskAnswer? {
        let isNamed: Bool = says("engagement educatif", "contrat cee")
        guard isNamed || has("animateur", "animatrice") || words.contains("colo") && has("boss", "travail", "anim"), isNamed || has("combien", "pay", "gagn", "salaire", "tarif"), !words.contains("ai"),
              let smic = SmicReference.hourlyGross(on: now, calendar: calendar) else { return nil }
        // 4,3 fois le SMIC de l'heure, par jour.
        let cents: Int = PayMath.roundedCents(smic * 43 / 10)
        return reply("En colo ou en centre : au moins \(WorkMessage.euros(cents)) brut par jour.", "Contrat d'engagement éducatif, 80 jours par an au plus. À vérifier", sheet: "F23425")
    }

    /// « Le Cesu, c'est quoi ? »
    private func cesu() -> AskAnswer? {
        guard words.contains("cesu"), !words.contains("combien") else { return nil }
        return reply("Un particulier s'en sert pour te déclarer. L'Urssaf fait ta fiche de paie.", "Baby-sitting, cours, ménage. À vérifier", sheet: "F2912")
    }
}
