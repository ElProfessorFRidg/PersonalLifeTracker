import Foundation

/// Les questions de la vraie vie au taf : malade, accident, démission, chômage, mutuelle, pause. Une phrase, et l'écran qui la règle. Pur.
struct AskTopics {
    let words: [String]
    let folded: String
    let facts: AppFacts
    var birth: Date? = nil
    var knowsTeam: Bool = true
    let now: Date
    let calendar: Calendar

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }

    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String?, message: WorkMessageKind? = nil) -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, message: message)
    }

    private var contract: ContractFact? { return facts.contract(on: now, calendar: calendar) }
    /// « Combien », « payé », « touche » : la question porte sur l'argent.
    private var asksMoney: Bool { return has("combien", "touch", "paye", "paie", "salaire", "gagn", "secu") }
    /// Un bilan de ce que t'as fait se calcule ailleurs.
    private var asksPast: Bool { return says("j ai fait", "j ai eu", "j ai bosse", "j ai pris", "combien de") }

    func answer() -> AskAnswer? {
        if let polite = SecretWords.reply(to: folded), !polite.isRain { return reply(polite.text, nil, nil) }
        if says("t es qui", "tu es qui", "qui es tu") { return reply("Ton carnet de bord. Rien ne sort de ton téléphone.", nil, nil) }
        return perk() ?? trouble() ?? leaving() ?? rules() ?? money() ?? daily()
    }

    // MARK: Les droits en plus

    private func perk() -> AskAnswer? {
        let kind: JobPerkKind
        if has("mutuelle") { kind = .health }
        else if has("cpf") || says("compte formation", "compte personnel de formation") { kind = .training }
        else if says("prime d activite", "prime activite", "la caf") { kind = .bonus }
        else if (has("visite") && has("medic", "medecin")) || says("medecine du travail", "medecin du travail") { kind = .checkup }
        else if has("revis", "partiel", "examen"), has("droit", "conge", "jour"), !has("combien", "quand") { kind = .studyLeave }
        else { return nil }
        guard let contract = contract, let perk = JobPerks.list(contract: contract, facts: facts, birth: birth, nets: [], now: now, calendar: calendar).first(where: { $0.kind == kind }) else {
            return reply("Ça dépend de ton contrat.", nil, contract == nil ? "employment" : "job_perks")
        }
        return reply("\(kind.title) : \(perk.value.prefix(1).lowercased() + perk.value.dropFirst()).", perk.detail, "job_perks")
    }

    // MARK: Les ennuis

    private func trouble() -> AskAnswer? {
        if has("accident", "blesse") {
            return reply("Soigne-toi, puis préviens ton taf sous 24 h.", "Un arrêt est payé dès le premier jour. À vérifier", "work_messages", message: .accident)
        }
        if has("malade", "maladie") || says("en arret", "arret de travail") {
            if asksMoney { return reply("La moitié de ton salaire, à partir du 4e jour.", "Si t'as fait 150 heures en trois mois. À vérifier", "leave") }
            return reply("Préviens ton taf, et envoie ton arrêt sous 48 h.", nil, "work_messages", message: .sick)
        }
        if says("en retard", "a la bourre"), !asksPast { return reply("Préviens-les, le message est prêt.", nil, "work_messages", message: .late) }
        if has("patron", "patronne", "chef", "cheffe", "responsable", "manager"), words.contains("veut") || words.contains("demande") || words.contains("appelle") {
            return reply("Regarde ce que ça te rapporte avant de répondre.", nil, "last_minute_offer")
        }
        return nil
    }

    // MARK: Partir

    private func leaving() -> AskAnswer? {
        if has("chomage") {
            guard let one = contract, let right = JobLossRight.of(contracts: facts.contracts, leaving: one, lastDay: one.end ?? now, leavesEarly: false, calendar: calendar) else {
                return reply("Il faut \(JobLossRight.neededDays) jours de contrat en deux ans.", "Pas après une démission, sauf exceptions. À vérifier", "leaving_job")
            }
            let when: String = one.end == nil ? "aujourd'hui" : "à la fin de ton contrat"
            return reply(right.isEnough ? "T'as assez de jours pour y avoir droit." : "Il te manque \(DonneesText.plural(right.missingDays, "jour", "jours")).",
                         "\(DonneesText.plural(right.days, "jour compté", "jours comptés")) \(when), il en faut \(JobLossRight.neededDays). Pas après une démission, sauf exceptions. À vérifier", "leaving_job")
        }
        if has("demission", "preavis") || says("quitter mon job", "quitter mon taf", "quitter mon travail", "arreter mon job", "arreter mon taf") {
            if let one = contract, LeavingJob.hasTerm(one.kind) {
                return reply("Avant la fin, il faut l'accord de ton taf, ou un CDI signé ailleurs.", "La lettre et ta dernière paie sont prêtes. À vérifier", "leaving_job")
            }
            return reply("Une lettre, puis un préavis.", "Sa durée est dans ta convention. La lettre et ta dernière paie sont prêtes.", "leaving_job")
        }
        return nil
    }

    // MARK: La règle

    private func rules() -> AskAnswer? {
        let asksRight: Bool = has("droit", "legal", "obligatoire", "obliger", "interdit", "maximum") || words.contains("max")
        if !asksRight { return nil }
        let isMinor: Bool? = JobPerks.age(birth: birth, on: now, calendar: calendar).map { $0 < 18 }
        if has("pause") {
            let young: String = "30 minutes au moins, dès 4 h 30 de taf."
            if isMinor == true { return reply(young, "À vérifier", "breaks") }
            return reply("20 minutes au moins, dès 6 h de taf.", isMinor == nil ? "Avant 18 ans : 30 minutes dès 4 h 30. À vérifier" : "À vérifier", "breaks")
        }
        if has("ferie"), !has("quand") {
            return reply("Fermé un jour où tu bosses d'habitude ? C'est payé.", "Dès trois mois de contrat, et tout de suite le 1er mai. À vérifier", "holiday_outlook")
        }
        if has("jours", "suite", "affilee", "repos", "dimanche") {
            if isMinor == true { return reply("Deux jours de repos de suite par semaine.", "À vérifier", "rest_alert") }
            return reply("Six jours de taf par semaine au plus.", isMinor == nil ? "Avant 18 ans : deux jours de repos de suite. À vérifier" : "À vérifier", "rest_alert")
        }
        if has("heure", "temps") {
            if isMinor == true { return reply("8 h par jour et 35 h par semaine au plus.", "À vérifier", "age_rules") }
            return reply("10 h par jour et 48 h par semaine au plus.", isMinor == nil ? "Avant 18 ans : 8 h et 35 h. À vérifier" : "À vérifier", "age_rules")
        }
        return nil
    }

    // MARK: L'argent

    private func money() -> AskAnswer? {
        if has("impot") { return reply("Rien à payer tant que tu restes sous le seuil étudiant.", "Je compte tes salaires de l'année. À vérifier", "tax_threshold") }
        if words.contains("doivent") || says("on me doit", "il me doit", "elle me doit", "doit de l argent") { return reply("Tout ce qu'on te doit est réuni dans Paie.", nil, "pay") }
        if says("il me manque", "il manque", "me manque t il"), words.contains("heures") || words.contains("heure") {
            return AskContext(words: words, folded: folded, facts: facts, now: now, calendar: calendar).contractLeft()
        }
        if says("mis de cote", "mettre de cote", "mes economies", "mon epargne") { return reply("Tes objectifs et leurs dates sont là.", nil, "savings") }
        if says("m acheter", "me payer", "m offrir") { return reply("Donne-moi le prix, je le compte en heures de taf.", nil, "price_tag") }
        return nil
    }

    // MARK: Tous les jours

    private func daily() -> AskAnswer? {
        if says("je rentre", "je serai chez moi", "je suis chez moi"), words.contains("heure") { return backHome() }
        if says("mon cv", "un cv", "mon curriculum") { return reply("Il se remplit tout seul avec tes jobs.", nil, "experience_log") }
        if says("les courses", "ma liste", "liste de courses"), !asksPast, !has("combien", "heure") { return reply("Ta liste est rangée par rayon.", nil, "shopping_list") }
        if !knowsTeam, words.contains("qui"), has("boss", "travail", "taf") { return reply("Ajoute ton équipe, et je te dirai qui est là.", nil, "team_swaps") }
        return nil
    }

    /// La fin du taf d'aujourd'hui ; le trajet, l'écran « Je rentre » le compte.
    private func backHome() -> AskAnswer {
        let today: [ShiftFact] = facts.shifts.filter { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: now) && $0.end > now }
        guard let last = today.max(by: { $0.end < $1.end }) else { return reply("Rien de prévu en taf d'ici ce soir.", nil, "going_home") }
        return reply("Tu finis à \(Formatting.clock(last.end, calendar: calendar)), puis le trajet.", nil, "going_home")
    }

    // MARK: Pas compris

    private static let hollow: Set<String> = ["faire", "fais", "fait", "faut", "veux", "veut", "voudrais", "peux", "peut", "dois", "doit", "suis", "etre", "avoir", "avec", "sans", "comment", "pourquoi",
                                              "combien", "quand", "quel", "quelle", "quoi", "mais", "plus", "moins", "tout", "tous", "bien", "aussi", "encore", "cette", "mois", "semaine", "jour", "jours",
                                              "annee", "aujourd", "demain", "hier", "soir", "matin", "heure", "heures", "mange", "beau", "job", "taf", "travail", "boulot"]

    /// La fonction qui répond le mieux aux mots de la question. Nil : rien d'assez proche.
    static func closest(_ question: String) -> ModuleDefinition? {
        let words: [String] = DonneesText.words(question).filter { $0.count >= 4 && !hollow.contains($0) }
        if words.isEmpty { return nil }
        var best: (module: ModuleDefinition, count: Int)? = nil
        for module in ModuleCatalog.optionalModules() where module.isAvailable {
            let known: [String] = ToolDoors.words(for: module)
            let count: Int = words.filter { SearchWords.finds(parts: [$0], in: known) }.count
            if count > (best?.count ?? 0) { best = (module, count) }
        }
        return best?.module
    }

    /// « J'ai pas compris » devient « C'est dans « Pourboires » » quand un écran en parle.
    static func orClosest(_ answer: AskAnswer, question: String) -> AskAnswer {
        if answer.understood { return answer }
        guard let module = closest(question) else { return answer }
        return AskAnswer(text: "Regarde dans « \(module.title) ».", basis: nil, understood: false, moduleID: module.id)
    }
}
