import Foundation

/// La vie au taf : la tenue, le téléphone, l'arrêt, les heures à rattraper. Une phrase et sa source.
/// Service-public, CNIL et Code du travail, lus le 26 décembre 2026. Pur.
struct AskWorkday {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", message: WorkMessageKind? = nil, page: AppPage? = nil, source: ContratSource? = nil, bars: [AskBar] = []) -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, message: message, page: page, bars: bars, source: source)
    }
    private func official(_ page: String) -> ContratSource { return ContratSource(title: "service-public \(page)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/\(page)") }

    private var contract: ContractFact? { return facts.contract(on: now, calendar: calendar) }
    private var isWork: Bool { return has("taf", "travail", "boulot", "job", "patron", "manager", "chef", "magasin", "caisse", "boss", "employeur") }
    private var asksRight: Bool { return words.contains("peux") || words.contains("peut") || words.contains("peuvent") || words.contains("puis") || has("droit", "interdit", "autoris", "legal", "oblige", "obligatoire", "normal") }

    func answer() -> AskAnswer? {
        for one in [missingHours, fewerHours, tillGap, workWhileSick, contractTerm, untilDay, shiftsLeft, pastLate, music, sickOuting, workOnLeave, clothes, phone, readMessages, makeUpHours, calledAtRest, shortRest, daysInRow, arriveLate, imposedExtra, leavingEmpty, scheduleNotice, smoke, dressing, closed, standing, signing, summerJob, eating, raise] {
            if let found = one() { return found }
        }
        return nil
    }

    /// « Il manque des heures sur ma paie. »
    private func missingHours() -> AskAnswer? {
        guard has("manque", "oubli"), words.contains("heures") || words.contains("heure"), has("paie", "paye", "salaire", "fiche", "bulletin") else { return nil }
        return reply("Compare avec les heures que t'as notées. Le message est prêt.", nil, "work_messages", message: .pay)
    }

    /// « On m'a enlevé des heures », « ils me donnent moins d'heures que mon contrat ».
    private func fewerHours() -> AskAnswer? {
        guard words.contains("heures"), !has("sup", "paie", "veux", "voudrais", "aimerais", "combien") else { return nil }
        let isCut: Bool = has("enleve", "retire", "baisse", "reduit", "reduire", "diminu", "coupe", "sucr") && (says("on m a", "ils m ont", "mes heures", "on me", "il m a", "elle m a", "on peut me") || isWork)
        guard isCut || says("moins d heures", "pas assez d heures") && (words.contains("contrat") || says("me donne", "me donnent", "me fait", "me font", "me met", "me mettent")) else { return nil }
        return reply("Les heures de ton contrat te sont dues. Les baisser, c'est avec ton accord.", "Les heures en plus du contrat, elles, peuvent s'arrêter. À vérifier", "work_messages", message: .schedule, source: official("F2339"))
    }

    /// « Je peux bosser pendant mon arrêt ? », « je peux partir en vacances en arrêt ? », « c'est quoi la carence ? »
    private func workWhileSick() -> AskAnswer? {
        if has("carence"), !words.contains("cdd") {
            return reply("Les 3 premiers jours d'un arrêt maladie : la Sécu ne les paie pas.", "Ton taf peut les payer, ta convention le dit. À vérifier", "leave", source: official("F3053"))
        }
        guard words.contains("arret") || says("arret maladie"), words.contains("peux") || asksRight else { return nil }
        if has("bosser", "travailler", "taffer") {
            return reply("Non, sauf si ton médecin l'autorise.", "Même ailleurs, même pas payé. Sinon la Sécu te réclame l'argent. À vérifier", source: official("F18724"))
        }
        if has("vacance", "voyage", "partir", "etranger") {
            return reply("Pas sans l'accord de ta caisse d'assurance maladie. Demande-lui avant de partir.", "Et suis ce que dit ton médecin. À vérifier", source: official("F303"))
        }
        return nil
    }

    /// « Mon CDD finit quand ? », « est-ce que mon CDD va être renouvelé ? »
    private func contractTerm() -> AskAnswer? {
        guard words.contains("cdd") || words.contains("contrat") else { return nil }
        if has("renouvel", "prolong"), asksRight || words.contains("combien") || words.contains("va") || words.contains("sera") {
            return reply("Ton taf décide. Deux fois au plus, 18 mois en tout.", "Sauf si ta convention dit autre chose. À vérifier", page: .employment, source: official("F38"))
        }
        guard words.contains("quand"), has("fini", "termin", "arret", "fin"), !has("essai", "heure", "paie", "paye") else { return nil }
        guard let one = contract, one.end != nil || words.contains("cdd") else { return nil }
        guard let end = one.end else { return reply("Pas de date de fin notée.", "Ajoute-la dans ton contrat.", page: .employment) }
        let left: Int = SchoolCalendarRules.daysBetween(now, end, calendar: calendar)
        return reply("\(DonneesText.capitalized(DonneesText.day(end, calendar: calendar))).", left > 0 ? "Dans \(DonneesText.plural(left, "jour", "jours"))." : nil, page: .employment)
    }

    /// « Je bosse combien d'heures d'ici Noël ? »
    private func untilDay() -> AskAnswer? {
        guard says("d ici"), words.contains("combien"), has("heure", "boss", "travail", "taf", "taff", "jour", "creneau", "shift"), !has("gagn", "touch", "paie", "paye", "euro"),
              let day = AskContext.namedDay(words, now: now, calendar: calendar, future: true) ?? DonneesText.weekdayDate(words, now: now, calendar: calendar, future: true), day > now else { return nil }
        let coming: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.start > now && $0.start < day }
        let when: String = "D'ici \(DonneesText.day(day, calendar: calendar))"
        if coming.isEmpty { return reply("Rien de noté en taf d'ici là.", "\(when), d'après ton planning dans l'app.") }
        return reply("\(Formatting.duration(minutes: coming.reduce(0) { $0 + $1.minutes })), en \(DonneesText.plural(coming.count, "créneau", "créneaux")).", "\(when), d'après ton planning dans l'app.")
    }

    /// « Combien de shifts il me reste ce mois ? » : on compte les créneaux, pas les heures.
    private func shiftsLeft() -> AskAnswer? {
        guard says("combien de shifts", "combien de creneaux", "combien de services", "combien de fois je bosse"), has("rest", "encore", "boss"), !words.contains("ai") else { return nil }
        let isWeek: Bool = words.contains("semaine")
        let span: DateInterval = isWeek ? FactPeriods.week(now, calendar: calendar) : FactPeriods.month(now, calendar: calendar)
        let coming: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.start > now && $0.start < span.end }
        let when: String = isWeek ? "cette semaine" : "ce mois-ci"
        if coming.isEmpty { return reply("Plus aucun \(when).", "D'après ton planning dans l'app.") }
        return reply("\(DonneesText.plural(coming.count, "créneau", "créneaux")) \(when), \(Formatting.duration(minutes: coming.reduce(0) { $0 + $1.minutes })).", "Le prochain : \(DonneesText.day(coming.map { $0.start }.min() ?? now, calendar: calendar)).")
    }

    /// « J'ai été en retard hier » : c'est passé, le message ne sert plus.
    private func pastLate() -> AskAnswer? {
        guard says("en retard", "a la bourre"), says("j ai ete", "j etais", "je suis arrive", "je suis arrivee"), !words.contains("combien"), words.contains("hier") || words.contains(where: { DonneesText.weekdays.contains($0) }) else { return nil }
        return reply("Ça se note dans ton carnet de retards.", nil, "delay_log")
    }

    private func music() -> AskAnswer? {
        guard has("musique", "ecouteur", "casque", "podcast", "radio"), asksRight, isWork else { return nil }
        return reply("Demande à ton responsable, c'est à lui de dire.", "Souvent non face aux clients ou près des machines.")
    }

    private func sickOuting() -> AskAnswer? {
        guard has("arret", "maladie"), !words.contains("arreter"), asksRight, has("sortir", "sors", "bouger", "dehors", "sortie") else { return nil }
        return reply("Regarde ce que dit ton arrêt. Si les sorties sont permises, sois chez toi de 9 h à 11 h et de 14 h à 16 h.", "Week-end compris, sauf « sorties libres ». À vérifier", source: official("F12415"))
    }

    private func workOnLeave() -> AskAnswer? {
        guard has("bosser", "travailler"), says("pendant mes conges", "pendant les conges", "pendant un conge", "pendant mes vacances", "en conge", "en conges", "pendant mes conges payes"), asksRight else { return nil }
        return reply("Non, pas pendant tes congés payés.", "On peut te réclamer l'argent du congé. À vérifier", source: ContratSource(title: "Code du travail, D3141-2", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000039348464"))
    }

    /// « J'ai fait une erreur de caisse », « on peut me retirer le trou de caisse ? »
    private func tillGap() -> AskAnswer? {
        let isTill: Bool = words.contains("caisse") && (has("erreur", "trou", "manqu", "ecart", "rembours", "tromp", "retir") || says("est fausse", "pas juste", "pas bonne"))
        let isBroken: Bool = says("j ai casse", "payer la casse", "rembourser la casse") && (isWork || words.contains("casse") && has("payer", "rembours", "retir"))
        let isWalkout: Bool = has("client") && says("sans payer", "pas paye") || says("j ai casse", "j ai fait tomber", "j ai renverse") && words.count <= 9 && !has("bras", "jambe", "pied", "doigt", "ongle", "telephone", "voiture", "figure")
        let isTaken: Bool = has("retire", "enleve", "preleve", "retient") && has("paie", "paye", "salaire") && says("on me", "mon patron me", "ils me", "mon chef me", "on m a")
        if isTaken, !isTill, !isBroken, !isWalkout, !has("net", "cotis", "impot", "pause", "repas", "mutuelle", "retard", "minute", "absence") {
            return reply("Les amendes sont interdites. Demande la raison par écrit.", "Les cotisations et tes absences, elles, se retirent. À vérifier", source: ContratSource(title: "Code du travail, L1331-2", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000006901446"))
        }
        guard isTill || isBroken || isWalkout else { return nil }
        return reply("Ça arrive. Personne peut te le retirer de ta paie.", "Sauf si c'est fait exprès pour nuire. À vérifier", source: ContratSource(title: "Code du travail, L1331-2", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000006901446"))
    }

    private func clothes() -> AskAnswer? {
        guard has("short", "tenue", "jean", "jogging", "casquette", "basket", "habille", "piercing", "tatouage", "vernis", "jupe"), !has("temps", "paye", "lave", "laver"), asksRight, isWork || has("impose", "short", "piercing", "tatouage") else { return nil }
        return reply("Oui, sauf si ton poste justifie une tenue.", "Hygiène, sécurité ou image du magasin. À vérifier", source: ContratSource(title: "service-public, tenue au travail", url: "https://www.service-public.gouv.fr/particuliers/actualites/A18391"))
    }

    private func phone() -> AskAnswer? {
        guard has("telephone", "portable", "tel", "iphone"), asksRight, isWork, !has("lire", "fouill", "regarder", "appel") else { return nil }
        return reply("Un usage court passe, tant que ça gêne pas ton taf.", "Le règlement du magasin peut être plus strict. À vérifier", source: ContratSource(title: "CNIL, le téléphone au travail", url: "https://www.cnil.fr/fr/lutilisation-du-telephone-au-travail"))
    }

    private func readMessages() -> AskAnswer? {
        guard has("lire", "fouill", "lit", "espionn", "surveill"), has("message", "mail", "sms", "telephone", "messagerie"), isWork, asksRight else { return nil }
        return reply("Tes messages perso, non. Ta boîte mail du taf, oui, sauf ce qui est marqué « Personnel ».", "À vérifier", source: ContratSource(title: "CNIL, messagerie professionnelle", url: "https://www.cnil.fr/fr/cnil-direct/question/messagerie-professionnelle-mon-employeur-peut-il-y-acceder"))
    }

    private func makeUpHours() -> AskAnswer? {
        guard has("rattrap", "recuper"), words.contains("heures") || words.contains("heure"), asksRight || words.contains("dois") || words.contains("doit") else { return nil }
        return reply("Seulement si tout le monde s'est arrêté : panne, intempéries, inventaire ou pont.", "Jamais pour une maladie ou une baisse d'activité. À vérifier", source: official("F125"))
    }

    private func calledAtRest() -> AskAnswer? {
        guard has("appel", "ecrire", "contacter", "joindre", "joignable", "repondre", "deranger"),
              says("pendant mon repos", "jour de repos", "jours de repos", "pendant mes conges", "pendant mes vacances", "en repos", "en conge", "en conges", "mon jour off", "mes jours off", "jour off", "en off", "en dehors du taf", "apres le taf", "hors du taf", "le soir"),
              asksRight || words.contains("dois") || says("on m appelle", "on m ecrit", "ils m appellent", "ils m ecrivent"), words.contains("on") || words.contains("ils") || words.contains("dois") || isWork else { return nil }
        return reply("On peut t'écrire, mais t'as pas à répondre.", "Sauf astreinte, prévue et compensée. À vérifier", source: official("F20873"))
    }

    /// « J'ai fini à minuit et je recommence à 7h » : le trou entre les deux, face aux 11 heures.
    private func shortRest() -> AskAnswer? {
        guard has("recommence", "reprend", "rebosse", "retravaill"), has("fini", "termin", "ferme", "debauch") else { return nil }
        let text: String = (" " + folded + " ").replacingOccurrences(of: " minuit ", with: " 0h ").replacingOccurrences(of: " midi ", with: " 12h ")
        let clocks: [Int] = DonneesText.matches(" ([01]?\\d|2[0-4]) ?(?:h|heures?)(?: ?([0-5]\\d))? ", in: text.replacingOccurrences(of: " ", with: "  ")).compactMap { (one: [String]) -> Int? in
            guard one.count > 2, let hour = Int(one[1]) else { return nil }
            return (hour % 24) * 60 + (Int(one[2]) ?? 0)
        }
        guard clocks.count == 2, clocks[0] != clocks[1] else { return nil }
        let gap: Int = (clocks[1] - clocks[0] + 1440) % 1440
        let length: String = Formatting.duration(minutes: gap)
        let rule: String = "Avant 18 ans : 12 heures. Un accord peut prévoir moins. À vérifier"
        let bars: [AskBar] = [AskBar(label: "Ton repos", spoken: "Ton repos", value: Double(gap), text: length, isMain: true), AskBar(label: "Minimum", spoken: "Minimum", value: 660, text: "11 h")]
        if gap >= 660 { return reply("\(length) de repos : c'est bon, le minimum est de 11 heures.", rule, "short_night", source: official("F990"), bars: bars) }
        return reply("\(length) de repos : c'est trop court, le minimum est de 11 heures.", rule, "short_night", source: official("F990"), bars: bars)
    }

    /// « J'ai bossé 6 jours d'affilée, c'est légal ? » : la loi compte du lundi au dimanche.
    private func daysInRow() -> AskAnswer? {
        guard says("d affilee", "de suite", "a la suite"), words.contains("jours"), asksRight,
              let count = zip(words, words.dropFirst()).first(where: { $0.1 == "jours" }).flatMap({ Int($0.0) }), (2...31).contains(count) else { return nil }
        let rule: String = "Du lundi au dimanche. Avant 18 ans : deux jours de repos de suite. À vérifier"
        if count <= 6 { return reply("Oui. Un jour de repos par semaine au moins.", rule, "rest_alert", source: official("F2327")) }
        if count <= 12 { return reply("Seulement si t'as eu un jour de repos dans chaque semaine.", rule, "rest_alert", source: official("F2327")) }
        return reply("Non. Il te faut un jour de repos dans chaque semaine.", rule, "rest_alert", source: official("F2327"))
    }

    /// « Je peux arriver plus tard demain ? »
    private func arriveLate() -> AskAnswer? {
        guard says("arriver plus tard", "commencer plus tard", "venir plus tard"), words.contains("peux") || words.contains("puis") || words.contains("pourrais") else { return nil }
        return reply("Demande avant, pas le matin même.", nil, "work_messages", message: .schedule)
    }

    private func imposedExtra() -> AskAnswer? {
        let isStaying: Bool = says("reste plus longtemps", "rester plus longtemps", "reste plus tard", "rester plus tard", "reste apres", "rester apres") && has("oblig", "forc", "impos")
        guard isStaying || (has("impos", "oblig", "forc") && (words.contains("sup") || has("supplementaire", "complementaire") || says("plus d heures", "heures en plus"))) else { return nil }
        guard let weekly = contract?.weeklyHours, weekly > 0 else { return reply("Ça dépend de ton contrat. Ajoute-le et je te dis.", nil, page: .employment) }
        if weekly >= HorNoticeLaw.fullTimeWeeklyHours { return reply("En principe oui, si on te prévient assez tôt.", "Temps plein. À vérifier", source: official("F2391")) }
        return reply("Oui, si on te prévient 3 jours avant et que ça reste dans la limite de ton contrat.", "Temps partiel. Sinon, tu peux dire non. À vérifier", source: official("F32428"))
    }

    private func leavingEmpty() -> AskAnswer? {
        guard words.contains("partir"), words.contains("peux"), says("y a personne", "il y a personne", "c est vide", "est vide", "y a pas de monde", "y a plus personne", "avant l heure") else { return nil }
        return reply("Demande avant de partir.", "Si c'est ton patron qui te libère, garde une trace.")
    }

    /// « Combien de temps à l'avance je dois avoir mon planning ? »
    private func scheduleNotice() -> AskAnswer? {
        if says("la veille", "au dernier moment", "le jour meme", "la veille pour le lendemain"), has("prevenir", "prevenu", "previen", "change", "appel"), asksRight, isWork {
            return reply("Non pour un changement d'horaires : 7 jours ouvrés avant, 3 au moins si un accord le prévoit.", "Temps partiel. À vérifier", "notice_check", source: official("F876"))
        }
        // « On m'a changé mon planning la veille » raconte la même chose sans poser la question.
        if says("la veille", "au dernier moment", "tout le temps", "sans arret", "sans prevenir", "sans me prevenir", "hier pour demain", "hier pour aujourd hui", "du jour au lendemain", "chaque semaine", "sans me demander"), has("change", "modifi", "boug"), has("planning", "horaire") {
            return reply("Pas normal sans accord : 7 jours ouvrés avant, 3 au moins si un accord le prévoit.", "Temps partiel. À vérifier", "notice_check", source: official("F876"))
        }
        if has("prevenir", "previen"), says("pour partir", "avant de partir", "pour quitter", "pour demissionner", "avant de demissionner", "pour arreter") {
            return reply("Ton préavis dépend de ton contrat et de ton ancienneté.", "À vérifier", "leaving_job")
        }
        guard says("a l avance", "en avance", "avant", "un changement", "d un changement", "me prevenir"), has("planning", "horaire", "prevenir", "prevenu"), says("combien de temps", "combien de jours", "quand on doit", "quel delai"), !has("train", "bus", "trajet") else { return nil }
        return reply("7 jours ouvrés avant un changement. 3 au moins si un accord le prévoit.", "Temps partiel. À vérifier", "notice_check", source: official("F876"))
    }

    private func smoke() -> AskAnswer? {
        guard has("clope", "cigarette", "fumer", "vapoter"), words.contains("pause") || asksRight, !has("arret") else { return nil }
        return reply("Pendant ta pause, oui. En plus, c'est ton patron qui décide.", "À vérifier", "breaks")
    }

    private func dressing() -> AskAnswer? {
        guard has("habillage", "deshabill") || says("temps de me changer", "me changer") && has("paye", "compte") else { return nil }
        return reply("Oui, en argent ou en repos, si ta tenue est obligatoire et que tu te changes sur place.", "À vérifier", source: official("F18211"))
    }

    private func closed() -> AskAnswer? {
        guard has("ferme", "fermeture"), has("paye", "salaire", "argent", "touch"), isWork, !has("ferie"), !words.contains("quand") else { return nil }
        return reply("En chômage partiel, au moins 60 % de ton brut.", "Sinon, demande par écrit ce que deviennent tes heures. À vérifier", source: official("F13898"))
    }

    private func standing() -> AskAnswer? {
        guard words.contains("debout") || has("asseoir", "assis", "chaise", "siege"), isWork || says("toute la journee"), asksRight else { return nil }
        return reply("On doit te laisser un siège à ton poste ou juste à côté.", "À vérifier", source: ContratSource(title: "Code du travail, R4225-5", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000018532161"))
    }

    private func signing() -> AskAnswer? {
        // « On m'a pas donné mon contrat. »
        if words.contains("contrat"), words.contains("pas") || words.contains("jamais") || words.contains("aucun"), has("donne", "recu", "signe", "envoye", "remis"), !has("ecole", "assurance") {
            let isShort: Bool = contract?.kind == .cdd || words.contains("cdd")
            return reply(isShort ? "Réclame-le par écrit : un CDD se remet dans les 2 jours ouvrables." : "Réclame-le par écrit : un CDD ou un temps partiel s'écrit toujours.", "À vérifier", page: .employment, source: official(isShort ? "F36" : "F15635"))
        }
        guard has("signer"), asksRight, words.count <= 7 else { return nil }
        return reply("Lis avant, et garde une copie. Un CDD ou un temps partiel s'écrit toujours.", "À vérifier", page: .employment, source: official("F15635"))
    }

    /// « Je peux garder mon job l'été ? » : la fin du contrat répond.
    private func summerJob() -> AskAnswer? {
        guard has("garder", "continuer"), has("job", "taf", "boulot", "contrat"), says("l ete", "cet ete", "pendant l ete", "pendant les vacances", "apres les cours", "apres le bac"), asksRight else { return nil }
        guard let contract = facts.job(on: now, calendar: calendar) else { return reply("Ajoute ton contrat, sa date de fin répond.", nil, page: .employment) }
        guard let end = contract.end else { return reply("Oui, ton contrat n'a pas de fin.", nil, page: .employment) }
        return reply("Ton contrat finit \(DonneesText.dayTitle(end, calendar: calendar)). Demande une suite avant.", nil, page: .employment)
    }

    private func eating() -> AskAnswer? {
        if has("manger", "dejeuner", "diner"), says("pendant ma pause", "a ma pause", "en pause"), asksRight { return reply("Oui, pendant ta pause tu fais ce que tu veux.", "À vérifier", "breaks") }
        guard has("repas"), words.contains("droit"), !has("ticket", "titre") else { return nil }
        return reply("Pas d'office. Regarde ta convention : elle peut prévoir un repas ou une prime.", "À vérifier", page: .employment)
    }

    private func raise() -> AskAnswer? {
        guard words.contains("augmentation"), words.contains("quand") || asksRight || has("demand") || words.contains("veux") || words.contains("voudrais"), !folded.contains(where: { $0.isNumber }) else { return nil }
        return reply("Payé au SMIC, tu montes avec lui le 1er janvier. Sinon, ça se demande.", "À vérifier", source: ContratSource(title: "service-public F2300", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F2300"))
    }
}
