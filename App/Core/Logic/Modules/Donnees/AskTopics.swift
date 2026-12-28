import Foundation

/// Les questions de la vraie vie au taf : malade, accident, démission, chômage, mutuelle, pause. Une phrase, et l'écran qui la règle. Pur.
struct AskTopics {
    let words: [String]
    let folded: String
    let facts: AppFacts
    var whole: AppFacts? = nil
    var birth: Date? = nil
    var knowsTeam: Bool = true
    let now: Date
    let calendar: Calendar

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }

    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String?, message: WorkMessageKind? = nil, page: AppPage? = nil) -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID ?? "", message: message, page: page)
    }

    private var contract: ContractFact? { return facts.contract(on: now, calendar: calendar) }
    /// « Combien », « payé », « touche » : la question porte sur l'argent.
    private var asksMoney: Bool { return has("combien", "touch", "paye", "paie", "salaire", "gagn", "secu") }
    /// Un bilan de ce que t'as fait se calcule ailleurs.
    private var asksPast: Bool { return says("j ai fait", "j ai eu", "j ai bosse", "j ai pris", "combien de") }

    func answer() -> AskAnswer? {
        if let polite = SecretWords.reply(to: folded), !polite.isRain { return reply(polite.text, nil, nil) }
        if says("t es qui", "tu es qui", "qui es tu") { return reply("Ton carnet de bord. Rien ne sort de ton téléphone.", nil, nil) }
        let topics: [() -> AskAnswer?] = [perk, trouble, leaving, rules, money, app, records, wondering, daily]
        for topic in topics {
            if let found = topic() { return found }
        }
        return nil
    }

    // MARK: Les droits en plus

    private func perk() -> AskAnswer? {
        let kind: JobPerkKind
        if has("mutuelle") { kind = .health }
        else if has("cpf") || says("compte formation", "compte personnel de formation") { kind = .training }
        else if says("prime d activite", "prime activite", "la caf") { kind = .bonus }
        else if (has("visite") && has("medic", "medecin")) || says("medecine du travail", "medecin du travail") { kind = .checkup }
        else if has("revis", "partiel", "exam"), has("droit", "conge", "jour"), !has("combien", "quand") { kind = .studyLeave }
        else { return nil }
        guard let contract = contract, let perk = JobPerks.list(contract: contract, facts: facts, birth: birth, nets: [], now: now, calendar: calendar).first(where: { $0.kind == kind }) else {
            return reply("Ça dépend de ton contrat.", nil, contract == nil ? "employment" : "job_perks")
        }
        return reply("\(kind.title) : \(perk.value.prefix(1).lowercased() + perk.value.dropFirst()).", perk.detail, "job_perks")
    }

    // MARK: Les ennuis

    private func trouble() -> AskAnswer? {
        if has("accident", "blesse") {
            if asksMoney { return reply("60 % de ton salaire dès le premier jour d'arrêt.", "80 % après 28 jours. À vérifier", "leave") }
            return reply("Soigne-toi, puis préviens ton taf sous 24 h.", "Un arrêt est payé dès le premier jour. À vérifier", "work_messages", message: .accident)
        }
        if has("malade", "maladie") || says("en arret", "arret de travail") {
            if asksMoney { return reply("La moitié de ton salaire, à partir du 4e jour.", "Si t'as fait 150 heures en trois mois. À vérifier", "leave") }
            var sick: AskAnswer = reply("Préviens ton taf, et envoie ton arrêt sous 48 h.", nil, "work_messages", message: .sick)
            sick.scene = .fever
            return sick
        }
        if says("en retard", "a la bourre", "dans les bouchons", "dans les embouteillages") || ["bouchon", "bouchons", "embouteillage", "embouteillages"].contains(folded.trimmingCharacters(in: .whitespaces)), !asksPast { return reply("Préviens-les, le message est prêt.", nil, "work_messages", message: .late) }
        if has("patron", "patronne", "chef", "cheffe", "responsable", "manager"), words.contains("veut") || words.contains("demande") || words.contains("appelle"), !says("comment s appelle") {
            return reply("Regarde ce que ça te rapporte avant de répondre.", nil, "last_minute_offer")
        }
        return nil
    }

    // MARK: Partir

    private func leaving() -> AskAnswer? {
        if has("chomage") {
            if has("entrepreneur", "autoentrepreneur") { return reply("Pas sur ce que tu gagnes en auto-entrepreneur : tu n'y cotises pas.", "Tes contrats de salarié comptent toujours. À vérifier", "leaving_job") }
            if has("demission") { return reply("Non, en principe. Quelques cas l'ouvrent, comme suivre ton conjoint qui déménage.", "À vérifier avec France Travail avant de partir.", "leaving_job") }
            guard let one = contract, let right = JobLossRight.of(contracts: facts.contracts, leaving: one, lastDay: one.end ?? now, leavesEarly: false, calendar: calendar) else {
                return reply("Il faut \(JobLossRight.neededDays) jours de contrat en deux ans.", "Pas après une démission, sauf exceptions. À vérifier", "leaving_job")
            }
            let when: String = one.end == nil ? "aujourd'hui" : "à la fin de ton contrat"
            return reply(right.isEnough ? "T'as assez de jours pour y avoir droit." : "Il te manque \(DonneesText.plural(right.missingDays, "jour", "jours")).",
                         "\(DonneesText.plural(right.days, "jour compté", "jours comptés")) \(when), il en faut \(JobLossRight.neededDays). Pas après une démission, sauf exceptions. À vérifier", "leaving_job")
        }
        if has("demission", "preavis") || says("quitter mon job", "quitter mon taf", "quitter mon travail", "arreter mon job", "arreter mon taf", "arreter mon travail", "arreter le taf", "arreter le travail") || (says("j arrete le taf", "j arrete mon taf", "j arrete le travail", "j arrete ce taf", "j arrete ce job", "j arrete de bosser la bas") && !words.contains(where: { $0.contains(where: { $0.isNumber }) })) || [" je veux partir ", " comment partir ", " je veux me barrer ", " je veux quitter "].contains(" " + folded + " ") {
            if words.contains("cdd") || contract.map({ LeavingJob.hasTerm($0.kind) }) == true {
                return reply("Avant la fin, il faut l'accord de ton taf, ou un CDI signé ailleurs.", "La lettre et ta dernière paie sont prêtes. À vérifier", "leaving_job")
            }
            return reply("Une lettre, puis un préavis.", "Sa durée est dans ta convention. La lettre et ta dernière paie sont prêtes.", "leaving_job")
        }
        return nil
    }

    // MARK: La règle

    private func rules() -> AskAnswer? {
        let asksRight: Bool = has("pause") && says("c est normal", "normal que") || has("droit", "legal", "obligatoire", "obliger", "interdit", "maximum") || words.contains("max")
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
        if has("heure", "temps") || words.contains("combien") && has("boss", "travail") {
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
            return AskContext(words: words, folded: folded, facts: facts, whole: whole, now: now, calendar: calendar).contractLeft()
        }
        if words.contains("smic"), !says("c est quoi"), let floor = SmicReference.hourlyGross(on: now, calendar: calendar) {
            let least: Double = NSDecimalNumber(decimal: floor).doubleValue
            let value: String = "Le SMIC : \(euros(least)) brut de l'heure."
            guard words.contains("suis") || words.contains("mon") || words.contains("gagne") || words.contains("je"), let one = contract, let mine = facts.hourlyGross(on: now, contract: one) else {
                return reply(value, "À vérifier", "pay")
            }
            let gap: Double = mine - least
            if abs(gap) < 0.005 { return reply(words.contains("plus") || has("sous", "moins", "dessous") ? "Non, pile au SMIC." : "Oui, pile au SMIC.", "\(euros(least)) brut de l'heure. À vérifier", "pay") }
            let isMore: Bool = words.contains("plus")
            return reply(gap > 0 ? "\(isMore ? "Oui" : "Non"), \(euros(gap)) de plus par heure." : "\(isMore ? "Non, t'es" : "T'es") \(euros(-gap)) en dessous.", "\(value) Moins possible avant 18 ans ou en alternance. À vérifier", "pay")
        }
        if has("acompte", "avance") && !says("en avance", "a l avance", "d avance") { return reply("Demande-le, le message est prêt.", nil, "work_messages", message: .advance) }
        if says("plus d heures"), has("avoir", "veux", "voudrais", "demander", "comment") { return reply("Demande-les, le message est prêt.", nil, "work_messages", message: .moreHours) }
        if says("de plus", "en plus"), let extra = extraHours, let one = contract, let rate = facts.hourlyGross(on: now, contract: one) {
            return reply("Environ \(euros(extra * rate)) brut de plus.", "Sans majoration.", "simulator")
        }
        if has("fiche", "bulletin", "paie", "paye"), has("erreur", "juste", "fausse", "faux", "correct", "bizarre") {
            return reply("Prends ta fiche en photo, je la compare à tes heures.", nil, "payslip_check")
        }
        // « Le 1er janvier, c'est payé double ? » : la règle, pas une somme.
        if has("double") && has("paye") || has("major"), !has("combien", "quand", "gagn"), says("1er janvier", "jour de l an", "nouvel an", "noel", "25 decembre", "1er novembre", "11 novembre", "14 juillet", "15 aout", "8 mai") {
            return AskAnswer(text: "La loi ne double que le 1er mai. Les autres, c'est ta convention.", basis: "À vérifier", understood: true, moduleID: "holiday_outlook",
                             source: ContratSource(title: "service-public F2405", url: AskRights.site + "F2405"))
        }
        if has("ferie", "janvier", "mai", "noel"), has("paye"), !has("combien", "quand", "gagn", "double", "major") { return reply("Ça dépend du jour et de ton planning.", nil, "holiday_outlook") }
        if says("mis de cote", "mettre de cote", "mes economies", "mon epargne") { return reply("Tes objectifs et leurs dates sont là.", nil, "savings") }
        if words.contains("accepter") || words.contains("accepte"), words.contains("peux") || words.contains("dois") || words.contains("j"), !has("cdi", "cdd", "contrat", "offre", "rupture") {
            return reply("Regarde ce que ça te rapporte avant de répondre.", nil, "last_minute_offer")
        }
        if folded.hasPrefix("combien pour aller"), !has("vacance") { return reply("Tes vrais temps de trajet sont là.", nil, "travel_calibration") }
        if says("m acheter", "me payer", "m offrir") || folded.hasPrefix("combien pour un") || folded.hasPrefix("combien pour m ") { return reply("Donne-moi le prix, je le compte en heures de taf.", nil, "price_tag") }
        return nil
    }

    // MARK: Tous les jours

    private func daily() -> AskAnswer? {
        if says("je rentre", "je serai chez moi", "je suis chez moi"), words.contains("heure") { return backHome() }
        if says("mon cv", "un cv", "mon curriculum") { return reply("Il se remplit tout seul avec tes jobs.", nil, "experience_log") }
        if says("les courses", "ma liste", "liste de courses"), !asksPast, !has("combien", "heure") { return reply("Ta liste est rangée par rayon.", nil, "shopping_list") }
        if asksAboutSomeone { return reply(knowsTeam ? "Personne à ce nom dans tes plannings d'équipe." : "Ajoute ton équipe, et je te dirai qui bosse quand.", nil, "team_swaps") }
        if !knowsTeam, words.contains("qui"), has("boss", "travail", "taf") || words.contains("ouvre") || words.contains("ferme") { return reply("Ajoute ton équipe, et je te dirai qui est là.", nil, "team_swaps") }
        return nil
    }

    private static let notNames: Set<String> = ["je", "j", "tu", "il", "elle", "on", "nous", "vous", "ils", "elles", "ca", "qui", "que", "quoi", "quand", "ou", "combien", "comment", "pourquoi", "est", "si", "et", "mais",
                                                "le", "la", "les", "un", "une", "mon", "ma", "mes", "ce", "cette", "demain", "hier", "aujourd", "hui", "ne", "pas", "me", "se", "y", "en", "a", "taf", "boulot", "travail"]

    /// « Léa bosse quand ? » : la question parle de quelqu'un d'autre, tes créneaux n'y répondent pas.
    private var asksAboutSomeone: Bool {
        guard words.count >= 2, words.count <= 7, let first = words.first, first.count >= 3, !AskTopics.notNames.contains(first), !DonneesText.weekdays.contains(first),
              !DonneesText.months.contains(where: { DonneesText.fold($0) == first }), ["bosse", "travaille", "taffe", "finit", "commence"].contains(words[1]) else { return false }
        return !["stage", "formation", "cours", "contrat", "service", "journee", "semaine", "fermeture", "ouverture", "ecole", "vacances", "noel"].contains(first)
    }

    /// « 4 h de plus », « 4h de plus ».
    private var extraHours: Double? {
        for (index, word) in words.enumerated() {
            if word.hasSuffix("h"), let hours = Double(word.dropLast()) { return hours }
            if index + 1 < words.count, words[index + 1].hasPrefix("h"), let hours = Double(word) { return hours }
        }
        return nil
    }

    private func euros(_ value: Double) -> String { return JobPerks.euros(Int((value * 100).rounded())) }

    // MARK: L'app elle-même

    private func app() -> AskAnswer? {
        if has("notif"), has("activ", "allum", "coupe", "desactiv", "regl", "change", "enlev") { return reply("Tu choisis lesquelles et quand.", nil, "smart_notifications") }
        // « Rappelle-moi d'activer… » est une tâche : seul le mot entier compte.
        if words.contains("rappel") || words.contains("rappels"), has("activ", "allum", "coupe", "desactiv", "regl", "enlev", "arrete", "vire") { return reply("Tu choisis lesquels et quand.", nil, "smart_notifications") }
        // « Ajoute un deuxième boulot », « j'ai un nouvel employeur ».
        let isNewJob: Bool = !DonneesText.matches(" (?:deuxieme|2e|2eme|second|nouveau|nouvel|autre) (?:taf|taff|boulot|job|travail|emploi|employeur|patron) $", in: " " + words.joined(separator: " ") + " ").isEmpty
        if isNewJob, has("ajout") || says("j ai un nouveau", "j ai un nouvel", "j ai un deuxieme", "j ai un autre"), !words.contains("peux"), !words.contains("puis"), !words.contains("droit") { return reply("Ajoute-le dans Emploi, une photo du contrat suffit.", nil, nil, page: .employment) }
        if has("agenda", "calendrier"), has("mets", "mettre", "ajout", "export", "synchro", "envoi", "envoy", "copi"), words.contains("planning") || words.contains("horaires") || words.contains("creneaux") || words.contains("semaine") || has("export", "synchro") {
            return reply("Partage ta semaine, puis « Ajouter à un agenda ».", nil, nil, page: .shareWeek)
        }
        if has("envoy", "envoi", "partag"), words.contains("planning") || words.contains("horaires"), !has("recu", "mail") { return reply("Ta semaine est prête à envoyer.", nil, nil, page: .shareWeek) }
        if has("export", "envoy", "envoi", "partag"), has("heure"), !has("mail") { return reply("Ton résumé est prêt à partager.", nil, "share_summary") }
        if says("une alarme", "un reveil", "le reveil", "reveille moi", "mon reveil"), has("mets", "mettre", "regle", "reveille", "change", "active") { return reply("Ton réveil se règle ici.", nil, "wake_alarm") }
        if has("resum", "bilan", "stat", "recap", "retro") || says("montre moi mon annee", "montre moi mon mois", "montre moi ma semaine", "voir mon annee", "voir mon mois", "voir ma semaine"), has("semaine", "mois", "annee"), !has("combien", "partag", "envoy", "export") {
            return reply("Ton récap est prêt.", nil, "recaps")
        }
        if says("mes stats", "mes statistiques", "mes recaps", "mes bilans"), !has("combien", "partag", "envoy", "export") { return reply("Tes chiffres sont là.", nil, "recaps") }
        if has("prenom"), has("change", "modifi", "mettre", "comment") { return reply("Dans les Réglages.", nil, nil, page: .settings) }
        if has("icone") { return reply("Dans les Réglages.", nil, nil, page: .settings) }
        // « J'ai eu mon planning », « ils ont changé mon planning » : il faut le remettre à jour.
        if has("planning", "horaire"), says("j ai eu", "j ai recu", "un nouveau planning", "mon nouveau planning", "ont change", "a change", "a ete change", "est sorti", "est tombe", "est arrive"), !words.contains("pas"), !words.contains("quand") { return reply("Une photo, un fichier ou un message, et il est à jour.", nil, nil, page: .planningImport) }
        if has("import", "scann") || words.contains("photo"), has("planning", "horaire", "import", "scann") { return reply("Une photo, un fichier ou un message suffit.", nil, nil, page: .planningImport) }
        if has("sauvegard", "backup") { return reply("Tout tient dans un fichier.", nil, nil, page: .backup) }
        if has("detect", "gps", "localis"), has("pas", "pourquoi", "marche", "arrive") { return reply("Le diagnostic te dit ce qui bloque.", nil, nil, page: .diagnostic) }
        if has("session", "pointage"), has("fauss", "faux", "corrig", "modifi") { return reply("Dis-moi la bonne heure, je corrige.", "« J'ai fini à 21 h 30 hier »", "voice_corrections") }
        if has("ajout", "supprim", "enlev", "annul"), has("creneau", "shift") { 
            return has("ajout") ? reply("Écris-le ici, je l'ajoute.", "« Samedi 10 h 19 h »", "planning_text") : reply("Touche-le dans Planning, puis « Supprimer ».", nil, nil)
        }
        return nil
    }

    // MARK: Ce que tes heures racontent

    private func records() -> AskAnswer? {
        let done: [SessionFact] = facts.sessions.filter { $0.activity == .work && $0.start <= now }
        if folded.contains("week end") || folded.contains("weekend"), folded.contains("combien de week"), !words.contains("avant") {
            let period: AskPeriod = AskRules.period(words.filter { !["week", "end", "ends", "weekend", "weekends"].contains($0) }, now: now, calendar: calendar)
                ?? AskPeriod(interval: FactPeriods.year(now, calendar: calendar), label: "cette année")
            let mine: [SessionFact] = done.filter { $0.start >= period.interval.start && $0.start < period.interval.end && [1, 7].contains(calendar.component(.weekday, from: $0.start)) }
            let count: Int = Set(mine.map { FactPeriods.week($0.start, calendar: calendar).start }).count
            return reply(count == 0 ? "Aucun week-end travaillé \(period.label)." : "\(DonneesText.plural(count, "week-end travaillé", "week-ends travaillés")) \(period.label).", "Samedi, dimanche ou les deux.", "weekly_balance")
        }
        if folded.contains("le plus tard"), has("fini", "termin", "sort") || words.contains("ai") && has("boss", "travail") {
            // Après minuit, c'est encore le soir de la veille.
            func hour(_ end: Date) -> Int { return (calendar.component(.hour, from: end) + 19) % 24 * 60 + calendar.component(.minute, from: end) }
            let ended: [(start: Date, end: Date)] = done.compactMap { (s: SessionFact) in s.end.map { (start: s.start, end: $0) } }
            guard let latest = ended.max(by: { hour($0.end) < hour($1.end) }) else { return nil }
            return reply("\(Formatting.clock(latest.end, calendar: calendar)), le \(DonneesText.day(latest.start, calendar: calendar)).", nil, "day_replay")
        }
        if has("gagn", "touch", "salaire", "paie"), has("moyenne") || says("par mois") {
            let months: [DateInterval] = (1...6).map { FactPeriods.month(now, calendar: calendar, offset: -$0) }
            let earned: [Double] = months.compactMap { facts.grossEstimate(in: $0, now: now, calendar: calendar) }.filter { $0 > 0 }
            if earned.isEmpty { return nil }
            return reply("Environ \(JobPerks.euros(Int((earned.reduce(0, +) / Double(earned.count)).rounded()) * 100)) brut par mois.",
                         "Moyenne sur \(DonneesText.plural(earned.count, "mois fini", "mois finis")), \(facts.rateNote).", "recaps")
        }
        return nil
    }

    /// « Où j'étais lundi ? », la période d'essai, un jour à poser : l'écran qui le montre.
    private func wondering() -> AskAnswer? {
        if says("periode d essai") {
            guard let one = contract, let end = one.trialEnd else { return reply("Sa date de fin n'est pas notée. Dis « ma période d'essai finit le 15 février ».", nil, nil, page: .employment) }
            let day: String = DonneesText.day(end, calendar: calendar)
            return reply(calendar.startOfDay(for: end) < calendar.startOfDay(for: now) ? "Finie depuis le \(day)." : "Jusqu'au \(day).", nil, nil, page: .employment)
        }
        if words.contains("ou"), says("j etais", "etais je") { return reply("Ta journée rejouée te le montre.", nil, "day_replay") }
        if says("ete paye", "ete payee", "recu ma paie"), !has("combien") { return reply("Compare ce que t'as reçu avec tes heures.", nil, "pay_reconciliation") }
        if has("poser", "pose"), words.contains("jour") || words.contains("jours"), !has("combien", "quand") {
            let isMany: Bool = words.contains("jours") || has("conge", "vacance")
            return reply(isMany ? "Demande-les, le message est prêt." : "Demande-le, le message est prêt.", nil, "work_messages", message: isMany ? .leave : .dayOff)
        }
        if has("poser", "prendre"), says("une semaine", "deux semaines", "2 semaines"), words.contains("peux") || words.contains("puis") || words.contains("comment") {
            return reply("Demande-la, le message est prêt.", nil, "work_messages", message: .leave)
        }
        if says("jour de repos", "jours de repos"), has("change", "echang", "deplace"), has("veux", "voudrais", "peux", "comment") { return reply("Demande-le, le message est prêt.", nil, "work_messages", message: .dayOff) }
        if says("de trou", "un trou"), !has("combien") { return reply("Tes trous sont dans Créneaux de révision.", nil, "study_slots") }
        if has("demand") || says("je peux poser", "comment poser", "comment je pose"), has("conge", "vacance") { return reply("Le message est prêt, avec tes dates.", nil, "work_messages", message: .leave) }
        if words.count <= 5, says("j ai"), words.contains("ans"), words.contains(where: { Int($0) != nil }) { return reply("Donne ta date de naissance, l'app suit tes règles à toi.", nil, "age_rules") }
        if words.count <= 9, words.first == "j", says("j habite") { return reply("Ajoute ton domicile.", nil, nil, page: .places) }
        if says("je commence un", "je commence mon", "stage commence", "alternance commence", "cdd commence", "cdi commence", "contrat commence", "mission commence", "je suis embauche", "j ai ete embauche"),
           has("stage", "alternance", "cdd", "cdi", "contrat", "mission", "apprentissage", "embauche"), !words.contains("pas"), !words.contains("quand") {
            return reply("Bravo. Une photo du contrat le remplit.", nil, nil, page: .employment)
        }
        if has("renouvel", "prolong", "reconduit"), words.contains("pas"), has("contrat", "cdd", "mission"), !has("combien", "peut", "peuvent", "si") {
            return reply("Aïe. Ta dernière paie et tes papiers se préparent ici.", nil, "leaving_job")
        }
        if says("je veux un cdi", "je voudrais un cdi", "avoir un cdi", "passer en cdi", "demander un cdi", "etre en cdi"), !has("conge", "prime", "combien", "differ", "obligat", "droit") {
            return reply("Demande-le avant la fin de ton contrat, par écrit c'est mieux.", "Un CDI juste après un CDD : pas de prime de 10 %, mais tes congés te suivent. À vérifier", "work_messages")
        }
        // « Mon CDD est renouvelé », « je suis passé en CDI » : la suite se note, sinon l'app croit que tu pars.
        if has("prolong", "renouvel", "reconduit", "reconduis") || says("passe en cdi", "passee en cdi", "signe un avenant", "eu un avenant"), !words.contains("pas"), !words.contains("si"), !has("combien", "peut", "peuvent", "comment", "fois", "quand", "abonnement", "carte", "passeport"),
           has("contrat", "cdd", "cdi", "avenant", "mission") || says("me prolonge", "me prolongent", "m ont prolonge", "m a prolonge", "suis prolonge", "suis prolongee") {
            return reply("Bien joué ! Change la date de fin dans ton contrat.", nil, nil, page: .employment)
        }
        // Le taf est trouvé : c'est le contrat qui s'ajoute.
        if says("j ai trouve", "je commence mon nouveau", "j ai signe", "je suis pris", "je suis prise", "j ai ete pris", "j ai ete prise"), has("taf", "job", "boulot", "travail", "contrat", "cdi", "cdd"), !words.contains("pas") {
            return reply("Bravo. Une photo du contrat le remplit.", nil, nil, page: .employment)
        }
        if says("nouveau job", "autre job", "changer de job", "changer de taf", "changer de travail", "cherche un job", "trouver un job") || folded == "nouveau taf" { return reply("Suis tes candidatures au même endroit.", nil, "job_hunt") }
        if words.contains("rib") || words.contains("iban") { return reply("Donne le nouveau à ton taf par écrit, avant la prochaine paie.", nil, nil) }
        if words.contains("min") || words.contains("minutes"), says("pour aller au taf", "pour aller bosser", "pour rentrer", "pour venir", "de trajet"), says("j ai mis", "je mets") { return reply("Tes vrais temps de trajet sont là.", nil, "travel_calibration") }
        if words.contains("km") || has("kilometre", "essence") { return reply("Tes trajets et leur prix sont là.", nil, "travel_cost") }
        if says("combien de temps") || says("trajet dure", "dure le trajet", "dure mon trajet"), says("pour aller", "pour rentrer", "pour venir", "le trajet", "mon trajet", "de trajet", "en trajet", "dans les transports", "dans le bus", "dans le metro", "dans le train", "sur la route") { return reply("Tes vrais temps de trajet sont là.", nil, "travel_calibration") }
        return nil
    }

    /// La fin du taf d'aujourd'hui ; le trajet, l'écran « Je rentre » le compte.
    private func backHome() -> AskAnswer {
        let today: [ShiftFact] = AskNight.ahead(facts, now: now, calendar: calendar)
        guard let last = today.max(by: { $0.end < $1.end }) else { return reply("Rien de prévu en taf d'ici ce soir.", nil, "going_home") }
        return reply("Tu finis à \(Formatting.clock(last.end, calendar: calendar)), puis le trajet.", nil, "going_home")
    }

    // MARK: Pas compris

    private static let hollow: Set<String> = ["faire", "fais", "fait", "faut", "veux", "veut", "voudrais", "peux", "peut", "dois", "doit", "suis", "etre", "avoir", "avec", "sans", "comment", "pourquoi",
                                              "combien", "quand", "quel", "quelle", "quoi", "mais", "plus", "moins", "tout", "tous", "bien", "aussi", "encore", "cette", "mois", "semaine", "jour", "jours",
                                              "annee", "aujourd", "demain", "hier", "soir", "matin", "heure", "heures", "mange", "beau", "job", "taf", "travail", "boulot",
                                              "regler", "changer", "modifier", "activer", "desactiver", "ouvrir", "gerer", "mettre", "cherche", "trouver", "pour", "avec", "dans"]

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
        // Un mot sur deux ou moins : « le code c'est combien » n'est pas Face ID.
        guard let found = best, found.count * 2 > words.count else { return nil }
        return found.module
    }

    /// « J'ai pas compris » devient « C'est dans « Pourboires » » quand un écran en parle.
    static func orClosest(_ answer: AskAnswer, question: String) -> AskAnswer {
        if answer.understood { return answer }
        guard let module = closest(question) else { return answer }
        return AskAnswer(text: "Regarde dans « \(module.title) ».", basis: nil, understood: false, moduleID: module.id)
    }
}
