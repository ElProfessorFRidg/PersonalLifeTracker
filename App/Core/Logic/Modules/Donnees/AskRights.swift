import Foundation

/// « Je peux refuser ? », « on peut me virer ? », « j'ai pas eu ma fiche de paie » : la règle en une phrase, avec sa source.
/// Service-public et Code du travail, lus le 26 décembre 2026. Pur.
struct AskRights {
    let words: [String]
    let folded: String
    let facts: AppFacts
    var birth: Date? = nil
    /// Part du brut gardée en net, en pour cent.
    var netRatio: Double? = nil
    let now: Date
    let calendar: Calendar

    static let site: String = "https://www.service-public.gouv.fr/particuliers/vosdroits/"

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", message: WorkMessageKind? = nil, page: AppPage? = nil, source: String? = nil) -> AskAnswer {
        let known: ContratSource? = source.map { ContratSource(title: "service-public \($0)", url: AskRights.site + $0) }
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, message: message, page: page, source: known)
    }

    private var contract: ContractFact? { return facts.contract(on: now, calendar: calendar) }
    private var weekly: Double { return contract?.weeklyHours ?? 0 }
    /// « Je peux », « on peut », « j'ai le droit », « c'est autorisé ».
    private var asksRight: Bool { return words.contains("peux") || words.contains("peut") || words.contains("peuvent") || has("droit", "interdit", "autoris", "legal", "oblige") }
    private var asksPast: Bool { return words.contains("combien") && words.contains("ai") && !words.contains("droit") }

    /// L'âge dit dans la question, sinon celui de la date de naissance.
    private var age: Int? {
        for index in words.indices.dropLast() where words[index + 1] == "ans" {
            if let years = Int(words[index]), (13...99).contains(years) { return years }
        }
        if has("mineur") { return 17 }
        return JobPerks.age(birth: birth, on: now, calendar: calendar)
    }

    func answer() -> AskAnswer? {
        for one in [distress, partialWork, income, lostPayslip, water, payslip, accused, bagSearch, youngWorker, noNotice, examAndWork, endBonus, shortChecks, seat, transitShare, sixHours, deductions, lastPapers, leaveAtTheEnd, lateFinish, nightRights, betweenSites, latePaid, leaveDeadline, yearBonus, holidayJob, pregnant, unsigned, training, trialShift, holidayPay, paidLeave, latePay, todayBreak, workload, sleep, swap, nightHours, night, yearlyLeave, internship, extraLimit, refusal, twoJobs, fired, mealTickets, taxReturn, badBoss, leaveEarly, overContract, restDays, mutualEnd, remote, retirement, withholding, contributions, aboutTheApp] {
            if let found = one() { return found }
        }
        return nil
    }

    // MARK: Quand ça va mal

    /// Des mots graves passent avant tout le reste, un prix ou un planning compris.
    static func grave(_ folded: String) -> AskAnswer? {
        let signs: [String] = ["suicid", " envie de mourir ", " veux mourir ", " me tuer ", " me foutre en l air ", " en finir avec la vie ", " plus envie de vivre "]
        guard signs.contains(where: { (" " + folded + " ").contains($0) }) else { return nil }
        return AskAnswer(text: "Appelle le 3114, c'est gratuit, jour et nuit. Quelqu'un t'écoute, maintenant.", basis: "En danger tout de suite : le 15.", understood: true)
    }

    /// Le burn-out va au médecin, pas à une règle.
    private func distress() -> AskAnswer? {
        guard says("burn out", "burnout", "au bout du rouleau") || (has("deprim", "depression", "angoiss") && !words.contains("pas")) else { return nil }
        return reply("Vois un médecin, il peut t'arrêter. Le médecin du travail te reçoit aussi à ta demande, sans passer par ton chef.",
                     "Si ça va très mal : 3114, gratuit, jour et nuit. À vérifier", source: "F2211")
    }

    // MARK: Temps plein

    /// « J'ai droit à des RTT ? » : au-dessus de 35 h, et si un accord le prévoit.
    private func restDays() -> AskAnswer? {
        guard words.contains("rtt") || words.contains("rtts") else { return nil }
        if weekly > 0, weekly <= HorNoticeLaw.fullTimeWeeklyHours {
            return reply("Non, en principe : ton contrat est à \(Formatting.duration(minutes: Int((weekly * 60).rounded()))) par semaine.", "Les RTT viennent au-dessus de 35 h, si un accord le prévoit. À vérifier", source: "F34151")
        }
        return reply("Oui, si un accord ou ta convention le prévoit.", "Au-dessus de 35 h par semaine. À vérifier", source: "F34151")
    }

    /// Un accord à deux, seulement pour un CDI.
    private func mutualEnd() -> AskAnswer? {
        // « C'est quoi » : le lexique l'explique déjà.
        guard has("rupture"), has("conventionnel"), !words.contains("quoi") else { return nil }
        if let kind = contract?.kind, kind != .cdi, kind != .autre { return reply("Pas pour ton contrat : c'est réservé au CDI.", "À vérifier", "leaving_job", source: "F19030") }
        return reply("C'est un accord avec ton employeur, il peut refuser. Un entretien, puis 15 jours pour changer d'avis.", "CDI seulement. Une indemnité, et le chômage si t'as assez bossé. À vérifier", source: "F19030")
    }

    private func remote() -> AskAnswer? {
        guard has("teletravail") || says("bosser de chez moi", "travailler de chez moi", "bosser a la maison", "travailler a la maison") else { return nil }
        return reply("Ça se demande, et ton employeur peut refuser.", "Si un accord ou une charte l'ouvre à ton poste, il doit dire pourquoi. À vérifier", source: "F13851")
    }

    /// Un trimestre : 150 heures au SMIC du 1er janvier, quatre par an au plus.
    private func retirement() -> AskAnswer? {
        guard has("retraite") || (has("trimestre") && (has("valid", "cotis") || words.contains("quoi"))) else { return nil }
        let start: Date = FactPeriods.year(now, calendar: calendar).start
        guard let smic = SmicReference.hourlyGross(on: start, calendar: calendar) else { return nil }
        let quarter: Int = Int(NSDecimalNumber(decimal: smic * 150).doubleValue.rounded(.up))
        let year: Int = calendar.component(.year, from: now)
        return reply("Tes heures comptent déjà : \(quarter)\u{00A0}€ brut en \(year), et t'as un trimestre.", "Quatre par an au plus, même avec un petit contrat. À vérifier", source: "F1761")
    }

    private func withholding() -> AskAnswer? {
        guard says("prelevement a la source", "taux neutre", "taux d impot", "taux d imposition", "taux personnalise", "taux de prelevement") else { return nil }
        return reply("Sans déclaration à ton nom, ton taf applique un taux par défaut, selon ton salaire du mois.", "Tu peux en demander un à toi sur impots.gouv.fr. À vérifier", "tax_threshold", source: "F34009")
    }

    /// « Combien je cotise ? » : ce qui part entre le brut et le net.
    private func contributions() -> AskAnswer? {
        guard has("cotis"), words.contains("combien") || words.contains("quoi") || asksRight else { return nil }
        let part: Int = max(0, 100 - Int((netRatio ?? PayPreferences.defaultNetRatio * 100).rounded()))
        return reply("Environ \(part)\u{00A0}€ sur 100\u{00A0}€ brut.", "Santé, retraite, chômage. Estimation", "pay")
    }

    // MARK: Quand ça se passe mal

    /// « On m'accuse de vol. » : la procédure, sans juger.
    private func accused() -> AskAnswer? {
        let isSummoned: Bool = says("convoque a un entretien", "convoquee a un entretien", "entretien disciplinaire", "entretien prealable", "un avertissement", "mise a pied")
        guard has("accus", "soupconn") || isSummoned else { return nil }
        return reply("Une sanction s'écrit et se motive. Si elle est lourde, on te convoque avant, et tu peux venir avec un collègue.", "Garde tes heures et les dates notées. À vérifier", "notes", source: "F2234")
    }

    /// « Ils peuvent fouiller mon sac ? »
    private func bagSearch() -> AskAnswer? {
        guard has("fouill", "ouvrir mon casier") || words.contains("casier") && has("ouvrir", "ouvert") && asksRight else { return nil }
        if words.contains("casier") { return reply("Seulement si le règlement intérieur le prévoit, et en te prévenant.", "À vérifier", source: "F32041") }
        guard has("sac", "poche", "affaire", "veste", "voiture") else { return nil }
        return reply("Pas sans te prévenir, ni sans ton accord.", "Par exemple pour chercher un objet volé. À vérifier", source: "F32041")
    }

    /// « Je peux bosser à 17 ans ? » : l'âge est dans la question, ou c'est le tien.
    private func youngWorker() -> AskAnswer? {
        guard asksRight || words.contains("combien"), words.contains("ans") || has("mineur"), has("boss", "travail", "taf", "job", "heure"), !words.contains("nuit"), !has("vacance", "deux", "pause", "paye", "gagn"), let years = age, years < 18 else { return nil }
        if years < 16 { return reply("Pendant les vacances seulement, la moitié au plus.", "Avec l'accord de tes parents et de l'inspection du travail. À vérifier", "age_rules", source: "F1649") }
        return reply("Oui : 8 h par jour et 35 h par semaine au plus, 2 jours de repos d'affilée, pas après 22 h.", "Avec l'accord de tes parents. À vérifier", "age_rules", source: "F2216")
    }

    /// « Mon planning a changé sans prévenir », « j'ai pas eu mon planning ».
    private func noNotice() -> AskAnswer? {
        guard has("planning", "horaire") else { return nil }
        if says("sans prevenir", "sans me prevenir", "sans me le dire", "sans mon accord"), has("chang", "modifi") {
            return reply("Pas normal : 7 jours ouvrés avant, 3 au moins si un accord le prévoit.", "Temps partiel. À vérifier", "notice_check", source: "F876")
        }
        if says("pas eu mon", "pas eu le", "pas recu mon", "pas recu le", "toujours pas mon", "toujours pas le", "j ai pas mon", "pas encore mon", "pas donne mon", "pas donne le", "pas envoye mon", "pas envoye le", "doivent mon planning", "doit mon planning"), !words.contains("ou") {
            return reply("Demande-le, le message est prêt.", "Une fois reçu, prends-le en photo.", "work_messages", message: .schedule)
        }
        return nil
    }

    /// « J'ai un exam pendant mon taf. »
    private func examAndWork() -> AskAnswer? {
        guard has("exam", "partiel", "bac", "epreuve", "controle", "interro"), !says("temps partiel"), words.contains("pendant") || says("en meme temps", "tombe sur", "le meme jour"), has("taf", "boulot", "travail", "service", "shift", "creneau"), !words.contains("combien") else { return nil }
        return reply("Préviens-les dès que t'as la date, le message est prêt.", "Tu peux aussi avoir des jours de révision.", "work_messages", message: .dayOff)
    }

    /// « Prime de fin de contrat ».
    private func endBonus() -> AskAnswer? {
        guard says("prime de fin de contrat", "indemnite de fin de contrat", "prime fin de contrat", "prime a la fin du contrat", "prime a la fin de mon contrat") else { return nil }
        guard let one = contract, one.kind == .cdd || one.kind == .interim else { return reply(contract == nil ? "10 % de ta paie, à la fin d'un CDD." : "Non, elle va avec un CDD ou l'intérim.", "Pas pour un job de vacances. À vérifier", "leaving_job") }
        return reply("10 % de tout ce que t'as gagné, à la fin du contrat.", "Pas pour un job de vacances, ni si tu refuses un CDI. À vérifier", "leaving_job")
    }

    // MARK: Ce qu'on te doit au quotidien

    /// « Je peux m'asseoir ? »
    private func seat() -> AskAnswer? {
        guard has("asseoir", "assoir", "assis", "chaise", "siege", "tabouret") || says("rester debout", "reste debout", "tout le temps debout", "toute la journee debout"), !words.contains("social"), asksRight || has("debout") || words.contains("dois") else { return nil }
        return AskAnswer(text: "Ton taf doit mettre un siège à ton poste ou juste à côté, même si tu bosses debout.", basis: "Ça ne donne pas le droit d'être assis toute la journée. À vérifier", understood: true, moduleID: "",
                         source: ContratSource(title: "Code du travail, R4225-5", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000018532161"))
    }

    /// « Navigo remboursé ? » : la moitié de l'abonnement, sauf petit temps partiel.
    private func transitShare() -> AskAnswer? {
        guard has("rembours", "prend en charge", "pris en charge"), has("transport", "navigo", "abonnement", "bus", "metro", "train", "tram"), !has("netflix", "salle", "sport") else { return nil }
        return AskAnswer(text: TransitRefund.isReduced(weekly) ? "Oui, une part de ton abonnement : la moitié, réduite selon tes heures." : "Oui, la moitié de ton abonnement au moins.",
                         basis: "Un abonnement, pas des tickets. À vérifier", understood: true, moduleID: "travel_cost", source: TransitRefund.source)
    }

    /// « Ma pause dure combien ? », « ma paie est bonne ? »
    private func shortChecks() -> AskAnswer? {
        let isLength: Bool = says("combien de temps", "de combien", "dure combien", "quelle duree", "elle dure")
        if words.contains("pause") && isLength && !words.contains("pris") && !words.contains("fait") || says("combien de temps pour manger") {
            let isYoung: Bool = age.map { $0 < 18 } ?? false
            return reply("\(isYoung ? 30 : 20) minutes au moins, dès \(isYoung ? "4 h 30" : "6 h") de taf.", "À vérifier", "breaks")
        }
        if says("ma paie est bonne", "ma paie est juste", "verifie ma paie", "ma paie est correcte", "ma paye est bonne", "verifier ma paie") { return reply("Prends ta fiche en photo, je la compare à tes heures.", nil, "payslip_check") }
        return nil
    }

    /// « Je bosse 6 h, j'ai une pause ? »
    private func sixHours() -> AskAnswer? {
        guard words.contains("pause"), has("boss", "travail", "taf"), !words.contains("fait"), !words.contains("pris"), !says("je suis en pause"),
              let found = DonneesText.matches(" (\\d{1,2}) ?(?:h|heures?)(?: ?([0-5]\\d))? ", in: " " + folded + " ").first, found.count > 2, let hours = Int(found[1]), hours <= 12, !says("a \(found[1])", "de \(found[1])", "jusqu a \(found[1])") else { return nil }
        let isYoung: Bool = age.map { $0 < 18 } ?? false
        let isDue: Bool = hours * 60 + (Int(found[2]) ?? 0) >= (isYoung ? 270 : 360)
        return reply(isDue ? "Oui, \(isYoung ? 30 : 20) minutes au moins." : "Pas obligatoire.", isYoung ? "Avant 18 ans, dès 4 h 30. À vérifier" : "Dès 6 h de taf. À vérifier", "breaks")
    }

    /// « Pourquoi mon net est plus bas ? » : les cotisations, avec ta part à toi.
    private func deductions() -> AskAnswer? {
        guard words.contains("net") || words.contains("brut") || has("cotisation"), says("pourquoi", "enleve", "enlevent", "retire", "prend combien", "perd combien", "combien de cotisations", "difference entre"), !words.contains("erreur") else { return nil }
        let share: String = netRatio.map { "Environ \(Int((100 - $0).rounded())) % du brut part en cotisations." } ?? "Une partie du brut part en cotisations."
        return reply(share, "Retraite, santé, chômage. Estimation, d'après ton réglage.", "pay")
    }

    // MARK: La paie

    /// « Solde de tout compte », « attestation France Travail » : les papiers du dernier jour.
    private func lastPapers() -> AskAnswer? {
        let settles: Bool = says("solde de tout compte", "solde tout compte")
        if says("certificat de travail"), !settles { return reply("Ton taf te le donne le dernier jour, quel que soit ton contrat.", "Garde-le. À vérifier", "leaving_job") }
        guard settles || says("attestation france travail", "attestation pole emploi", "attestation employeur", "document d assurance chomage", "papiers de fin de contrat", "documents de fin de contrat") else { return nil }
        if settles && (has("sign") || asksRight) { return reply("T'es pas obligé de le signer. Si tu signes, t'as 6 mois pour contester.", "À vérifier", "leaving_job", source: "F86") }
        return settles ? reply("Tout ce que ton taf te verse en partant : dernier salaire, congés pas pris, primes.", "Prêt à la fin du contrat. À vérifier", "leaving_job", source: "F86")
            : reply("Ton taf doit l'avoir prête à la fin du contrat. Sans elle, pas de chômage.", "À aller chercher sur place, l'envoi n'est pas obligatoire. À vérifier", "leaving_job", source: "F2867")
    }

    /// Les congés pas pris d'un CDD sont payés à la fin.
    private func leaveAtTheEnd() -> AskAnswer? {
        guard has("conge"), !words.contains("reste"), says("fin de contrat", "fin du contrat", "fin de mon contrat", "fin du cdd", "fin de cdd", "fin de mon cdd", "pas pris", "conges non pris", "si je pars", "quand je pars", "payes a la fin") || folded.hasSuffix("conges payes a la fin"), !has("pose", "sabbat") else { return nil }
        let isShort: Bool = contract?.kind == .cdd || says("du cdd", "de cdd", "mon cdd")
        return isShort ? reply("Ceux que t'as pas pris te sont payés à la fin, au moins 10 % de tout ton brut.", "Sauf si tu passes en CDI : tu les gardes. À vérifier", "leaving_job", source: "F2931")
            : reply("Ceux que t'as pas pris te sont payés avec ton dernier salaire.", "À vérifier", "leaving_job", source: "F24661")
    }

    /// « 13e mois », « prime de fin d'année » : jamais dans la loi, souvent dans la convention.
    private func yearBonus() -> AskAnswer? {
        guard ["j ai une prime", "est ce que j ai une prime", "j ai droit a une prime", "y a une prime", "j aurai une prime", "les primes"].contains(folded) || says("13e mois", "13eme mois", "treizieme mois", "13 e mois", "prime de fin d annee", "prime de noel", "prime noel", "prime d ete", "prime annuelle"), !has("recu", "touche", "eu") || asksRight else { return nil }
        return reply("Pas obligatoire, sauf si ton contrat, ta convention ou l'habitude de ta boîte le prévoit.", "À vérifier", source: "F2301")
    }

    /// « Je peux bosser pendant les vacances ? » : à 14 et 15 ans, la moitié au plus.
    private func holidayJob() -> AskAnswer? {
        guard has("vacance"), has("boss", "travail", "taf", "job"), says("je peux", "peut on", "on peut", "j ai le droit", "quel age", "a partir de quel age"), !has("pris", "poser", "pose", "refus") else { return nil }
        if let years = age, years < 14 { return reply("Pas avant 14 ans.", "À vérifier", "age_rules", source: "F1649") }
        if let years = age, years < 16 { return reply("Oui, si elles durent 14 jours ou plus, et la moitié au maximum.", "Avec l'accord de tes parents et de l'inspection du travail. À vérifier", "age_rules", source: "F1649") }
        if let years = age, years >= 18 { return reply("Oui, autant que ton contrat et la loi le permettent.", nil, "age_rules") }
        return reply("Oui, dès 16 ans, avec l'accord de tes parents.", "À 14 et 15 ans : la moitié des vacances au plus. À vérifier", "age_rules", source: "F1649")
    }

    /// « J'ai perdu ma fiche de paie ».
    private func lostPayslip() -> AskAnswer? {
        guard has("fiche", "bulletin"), has("paie", "paye", "salaire"), has("perdu", "perdre", "retrouve", "duplicata", "copie") else { return nil }
        return reply("Demande un double à ton employeur, il doit en garder un 5 ans.", "Rien ne l'oblige à te le donner. À vérifier", source: "F559")
    }

    /// « Je peux boire pendant le service ? » : l'eau est due, toute l'année.
    private func water() -> AskAnswer? {
        guard words.contains("eau") || has("bouteille", "soif"), asksRight || has("boire", "boss", "taf", "travail", "service", "patron", "chef"), !has("douche", "facture", "fuite", "achet") else { return nil }
        return AskAnswer(text: "L'eau, ton taf doit même t'en donner, potable et fraîche.", basis: "À vérifier", understood: true,
                         source: ContratSource(title: "Code du travail, R4225-2", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000051679293"))
    }

    private func payslip() -> AskAnswer? {
        guard has("fiche", "bulletin"), has("paie", "paye", "salaire"), words.contains("pas") || words.contains("jamais") || words.contains("manque"),
              words.contains("eu") || has("recu", "recois", "donne", "envoy", "manque"), !has("erreur", "juste", "correct", "compri", "heure") else { return nil }
        let text: String = "On te la doit à chaque paie. Le message est prêt."
        return AskAnswer(text: text, basis: "À vérifier", understood: true, moduleID: "work_messages", message: .payslip,
                         source: ContratSource(title: "Code du travail, L3243-2", url: "https://www.legifrance.gouv.fr/codes/id/LEGISCTA000006178028"))
    }

    /// « J'ai pas signé de contrat » : un temps partiel ou un contrat avec une fin s'écrit toujours.
    private func unsigned() -> AskAnswer? {
        guard has("contrat"), has("sign", "ecrit") || says("pas de contrat", "sans contrat", "pas eu de contrat", "pas recu mon contrat", "pas recu de contrat"),
              words.contains("pas") || words.contains("sans") || words.contains("jamais") || asksRight || has("obligatoire") else { return nil }
        if let one = contract, one.kind == .cdi, weekly >= HorNoticeLaw.fullTimeWeeklyHours {
            return reply("Un CDI à temps plein peut se faire sans écrit. Demande-le quand même.", "Ta convention peut l'exiger. À vérifier", page: .employment, source: "F15635")
        }
        return reply("Il doit être écrit. Demande-le, et garde tes heures notées.", "CDD ou temps partiel. À vérifier", page: .employment, source: "F15635")
    }

    /// « C'est payé double un férié ? »
    private func holidayPay() -> AskAnswer? {
        let isMay: Bool = says("1er mai", "1 mai", "premier mai")
        let isNamed: Bool = has("ferie") || isMay || AskContext.namesDay(" " + folded + " ")
        if words.contains("solidarite") || words.contains("pentecote") && has("paye") {
            return reply(words.contains("solidarite") ? "7 heures de taf par an, sans paie en plus. Ton taf choisit le jour." : "Pas toujours : c'est souvent la journée de solidarité, travaillée sans paie en plus.",
                         "À temps partiel, c'est réduit selon ton contrat. À vérifier", "holiday_outlook", source: "F39809")
        }
        guard isNamed, has("paye", "major", "double"), !words.contains("combien"), !words.contains("quand") else { return nil }
        if has("ferme", "chome") || says("pas bosse", "pas travaille", "bosse pas", "travaille pas") {
            return reply("Si c'est un jour où tu bosses d'habitude, oui.", "Dès trois mois de contrat, et tout de suite le 1er mai. À vérifier", "holiday_outlook", source: "F2405")
        }
        if isMay { return reply("Oui, le 1er mai est payé double si tu bosses.", "À vérifier", "holiday_outlook", source: "F2405") }
        return reply("Le 1er mai, oui, double. Les autres, c'est ta convention qui décide.", "À vérifier", "holiday_outlook", source: "F2405")
    }

    /// « Ma paie en avance », « je suis payé en retard », « le virement est arrivé ? »
    private func latePay() -> AskAnswer? {
        if has("paie", "paye", "salaire"), says("en avance"), words.contains("avoir") || words.contains("demander") { return reply("Demande un acompte, le message est prêt.", nil, "work_messages", message: .advance) }
        if has("paie", "paye", "salaire", "virement"), says("en retard") { return reply("Réclame par écrit, le message est prêt.", nil, "work_messages", message: .pay) }
        if words.contains("virement"), has("arrive", "recu", "tombe"), !folded.contains(where: { $0.isNumber }) { return reply("Regarde ton compte, puis note ce que t'as reçu.", nil, "pay_date") }
        return nil
    }

    private func training() -> AskAnswer? {
        guard has("formation"), has("paye", "remuner"), !has("compte", "cpf") else { return nil }
        return reply("Si ton taf te l'impose, oui, comme du taf.", "À vérifier", source: "F11267")
    }

    /// Un essai avant l'embauche n'est pas la période d'essai.
    private func trialShift() -> AskAnswer? {
        guard has("essai"), !words.contains("fini"), !words.contains("quand"), has("paye", "remuner", "gratuit") else { return nil }
        if words.contains("periode") { return reply("Oui, au prix de ton contrat.", "À vérifier", source: "F1643") }
        return reply("Un test court avant l'embauche, souvent pas payé. Si tu fais le vrai taf, c'est du taf.", "La période d'essai, elle, est toujours payée. À vérifier", source: "F309")
    }

    private func paidLeave() -> AskAnswer? {
        guard has("conge", "vacance"), has("paye"), says("pendant mes conges", "pendant les conges", "pendant mes vacances", "en conge", "en conges", "en vacances", "mes conges sont", "les conges sont"),
              !words.contains("combien"), !has("quoi") else { return nil }
        return reply("Oui, tes congés payés sont payés comme si tu bossais, ou un peu mieux.", "Pas un congé sans solde. À vérifier", "leave", source: "F2258")
    }

    /// « J'ai bossé combien de nuits ? », « combien d'heures la nuit ? » : de 21 h à 6 h, comme la loi.
    private func nightHours() -> AskAnswer? {
        guard words.contains("nuit") || words.contains("nuits"), words.contains("combien") || folded == "mes heures de nuit", !has("paye", "gagn", "touch", "dorm", "major", "couch"), !asksRight else { return nil }
        let period: AskPeriod = AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: FactPeriods.month(now, calendar: calendar), label: "ce mois-ci")
        var total: Double = 0
        var evenings: Set<Date> = []
        for one in facts.sessions where one.activity == .work && one.start >= period.interval.start && one.start < min(period.interval.end, now) {
            let end: Date = min(one.end ?? now, now)
            let day: Date = calendar.startOfDay(for: one.start)
            for offset in -1...1 {
                guard let eve = calendar.date(byAdding: .day, value: offset, to: day), let next = calendar.date(byAdding: .day, value: 1, to: eve),
                      let from = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: eve), let until = calendar.date(bySettingHour: 6, minute: 0, second: 0, of: next) else { continue }
                let length: Double = min(end, until).timeIntervalSince(max(one.start, from))
                if length > 0 {
                    total += length
                    evenings.insert(eve)
                }
            }
        }
        if evenings.isEmpty { return reply("Aucune heure de nuit \(period.label).", "Entre 21 h et 6 h.", "day_replay") }
        return reply("\(Formatting.duration(minutes: Int((total / 60).rounded()))) de nuit \(period.label), sur \(DonneesText.plural(evenings.count, "soir", "soirs")).", "Entre 21 h et 6 h, pauses comprises.", "day_replay")
    }

    private func internship() -> AskAnswer? {
        guard has("stage"), has("paye", "gratif", "gagn", "touch", "remuner", "salaire"), !asksPast else { return nil }
        let rate: Int = InternPay.rateCents(on: now, calendar: calendar)
        return AskAnswer(text: "Au moins \(WorkMessage.euros(rate)) de l'heure, si ton stage dépasse deux mois.", basis: "En dessous, ton entreprise choisit. À vérifier",
                         understood: true, moduleID: "", source: InternPay.source)
    }

    private func mealTickets() -> AskAnswer? {
        guard has("ticket", "titre", "cheque"), has("resto", "restau", "dejeuner") else { return nil }
        return reply("Ton taf choisit d'en donner ou pas. S'il en donne : un par repas compris dans tes horaires.", "Temps partiel compris. À vérifier", source: "F21059")
    }

    private func taxReturn() -> AskAnswer? {
        guard has("declar"), has("revenu", "impot", "salaire", "paie", "paye", "gagn") || words.contains("dois") && !has("accident", "vol", "perte", "arret", "maladie") else { return nil }
        if let years = age, years < 18 { return reply("Pas toi : tes parents s'en occupent.", "À vérifier", "tax_threshold", source: "F1228") }
        return reply("Oui, sauf si t'es rattaché à tes parents : c'est eux qui déclarent.", "Étudiant de moins de 25 ans : seulement ce qui dépasse le seuil. À vérifier", "tax_threshold", source: "F1228")
    }

    // MARK: Les horaires

    /// « J'ai 17 ans, je peux bosser la nuit ? » : jamais un total d'heures.
    private func night() -> AskAnswer? {
        guard words.contains("nuit") || words.contains("nuits"), asksRight, let years = age, years < 18 else { return nil }
        return reply("Non, pas entre \(years < 16 ? "20" : "22") h et 6 h.", "Rares exceptions, par métier. À vérifier", "age_rules", source: "F1688")
    }

    /// « J'ai 17 ans, je peux finir à minuit ? »
    private func lateFinish() -> AskAnswer? {
        guard asksRight, let years = age, years < 18, has("fini", "ferm", "termin", "commenc", "boss", "travail") else { return nil }
        let limit: Int = years < 16 ? 20 : 22
        let said: [Int] = DonneesText.matches("\\b(\\d{1,2}) ?h", in: folded).compactMap { $0.count > 1 ? Int($0[1]) : nil }
        if has("ferm"), said.isEmpty, !words.contains("minuit") { return reply("Oui, si t'as fini avant \(limit) h.", "Moins de \(years < 16 ? "16" : "18") ans. À vérifier", "age_rules", source: "F1688") }
        guard words.contains("minuit") || said.contains(where: { $0 > limit || $0 < 6 }) else { return nil }
        return reply("Non, pas entre \(limit) h et 6 h.", "Rares exceptions, par métier. À vérifier", "age_rules", source: "F1688")
    }

    /// « J'ai droit à quoi si je bosse la nuit ? »
    private func nightRights() -> AskAnswer? {
        guard words.contains("nuit") || words.contains("nuits"), has("droit"), has("quoi", "avantage", "compens"), !has("dorm", "repos") else { return nil }
        return reply("Du repos en plus, et souvent une majoration selon ta convention.", "Pour les travailleurs de nuit. À vérifier", "pay", source: "F2212")
    }

    /// « Le trajet entre deux magasins est payé ? »
    private func betweenSites() -> AskAnswer? {
        if ["mon trajet est paye", "le trajet est paye", "est ce que mon trajet est paye", "mes trajets sont payes", "le trajet est il paye", "on est paye pour le trajet"].contains(folded.trimmingCharacters(in: CharacterSet(charactersIn: " ?"))) {
            return reply("Non, venir au taf ne compte pas comme du taf.", "Entre deux lieux de taf, oui. À vérifier", "travel_cost", source: "F20712")
        }
        guard has("trajet", "deplacement", "route"), has("paye", "compte", "remuner"), says("entre deux", "entre 2", "entre les deux", "d un magasin a l autre", "d un site a l autre") else { return nil }
        return reply("Oui. Aller d'un lieu de taf à l'autre, c'est du temps de taf.", "Pas ton trajet depuis chez toi. À vérifier", "multi_site", source: "F20712")
    }

    /// « Je suis payé si je suis en retard ? »
    private func latePaid() -> AskAnswer? {
        guard says("en retard", "a la bourre"), says("si je suis", "quand je suis", "si j arrive", "quand j arrive"), has("paye", "retenu", "enlev", "retir", "salaire") else { return nil }
        return reply("Pas les minutes ratées. Mais on peut pas te retirer plus que ça.", "Une amende est interdite. À vérifier", "delay_log", source: "F2234")
    }

    /// « Je suis au chômage technique » : pas le chômage tout court.
    private func partialWork() -> AskAnswer? {
        guard says("chomage technique", "chomage partiel", "activite partielle") else { return nil }
        return reply("60 % de ton brut pour les heures perdues, à peu près 72 % du net.", "Ton employeur te les verse avec ta paie. À vérifier", "pay", source: "F13898")
    }

    /// « J'ai droit au RSA ? »
    private func income() -> AskAnswer? {
        guard words.contains("rsa"), !has("declar", "parent", "impot") else { return nil }
        return reply("Avant 25 ans, il faut 2 ans de taf à temps plein sur les 3 dernières années.", "Étudiant : pas sans ça, sauf si t'élèves un enfant sans conjoint. À vérifier", source: "F286")
    }

    /// « Je dois poser mes congés avant quand ? »
    private func leaveDeadline() -> AskAnswer? {
        guard has("conge"), has("pos", "prendre"), says("avant quand", "quand je dois", "quand est ce que je dois", "jusqu a quand", "date limite") else { return nil }
        return reply("Souvent avant le 31 mai. Ta boîte peut fixer une autre date.", "À vérifier", "leave", source: "F2258")
    }

    private func yearlyLeave() -> AskAnswer? {
        guard has("conge"), words.contains("combien"), says("par an", "par annee", "par mois", "droit a combien", "droit de conges"), !words.contains("reste") else { return nil }
        return reply("2,5 jours par mois de taf, 30 pour un an complet.", "Du lundi au samedi, même à temps partiel. À vérifier", "leave", source: "F2258")
    }

    /// « Je peux faire combien d'heures en plus ? » : la limite du temps partiel, sur tes heures à toi.
    private func extraLimit() -> AskAnswer? {
        let isExtra: Bool = has("complementaire") || says("heures en plus", "heure en plus", "heures de plus")
        let asksMost: Bool = words.contains("max") || has("maximum", "limite") || words.contains("combien") && says("je peux", "peuvent me", "peut me", "on peut", "il peut", "j ai le droit")
        guard isExtra, asksMost, weekly > 0, weekly < HorNoticeLaw.fullTimeWeeklyHours, !has("gagn", "touch", "paye", "major"), !says("j ai fait") else { return nil }
        let tenth: String = ContractHoursText.hours(Int((weekly * 6).rounded()))
        let third: String = ContractHoursText.hours(Int((weekly * 20).rounded()))
        return reply("\(tenth) par semaine, un dixième de ton contrat.", "Un accord peut monter à un tiers, \(third), et toujours moins de 35 h en tout. À vérifier", source: "F32428")
    }

    private func refusal() -> AskAnswer? {
        // « Mon patron refuse mes congés » : ses dates à lui, pas ton droit.
        if has("refus"), has("conge", "vacance"), !says("je refuse", "refuser de") {
            return reply("Il peut refuser tes dates, pas tes congés.", "Une fois acceptées, il ne peut plus les changer dans le mois avant ton départ, sauf urgence. À vérifier", "leave", source: "F2258")
        }
        guard has("refus") || says("dire non"), asksRight || says("dire non") else { return nil }
        let isExtra: Bool = words.contains("sup") || has("supplementaire", "complementaire") || says("plus d heures", "heures en plus")
        let isSchedule: Bool = has("creneau", "horaire", "planning", "changement", "shift", "remplac", "dimanche", "samedi", "taf", "bosser", "travail", "venir") || says("dire non pour ce soir", "dire non pour demain", "dire non ce soir", "dire non demain", "dire non a mon chef")
        guard isExtra || isSchedule else { return nil }
        let isFull: Bool = weekly >= HorNoticeLaw.fullTimeWeeklyHours
        if isFull { return reply("Ça dépend de ton contrat et de ta convention.", "Temps plein. À vérifier", page: .employment) }
        if isExtra {
            return reply("Oui, si on te prévient moins de 3 jours avant, ou si ça dépasse la limite de ton contrat.", "Temps partiel. À vérifier", source: "F32428")
        }
        return reply("Oui, si le changement tombe sur tes cours, un autre job ou une obligation familiale.", "Temps partiel : dis-le à ton taf. À vérifier", "notice_check", source: "F876")
    }

    private func twoJobs() -> AskAnswer? {
        let isTwo: Bool = says("deux jobs", "2 jobs", "deux tafs", "2 tafs", "deux boulots", "2 boulots", "deux emplois", "2 emplois", "deux contrats", "2 contrats", "deuxieme job", "deuxieme taf", "second job", "autre job en meme temps", "deux employeurs", "deux patrons", "2 patrons", "deuxieme boulot", "deuxieme travail", "second taf", "second boulot", "2e job", "2eme job", "2e taf", "2eme taf", "autre job a cote", "autre taf a cote", "dans deux endroits", "a deux endroits", "dans 2 endroits", "a 2 endroits", "deux endroits differents") || has("cumul")
        // « Je dépasse le maximum avec mes deux jobs ? » : la semaine, tous jobs réunis.
        if isTwo, has("depass") || words.contains("max") || words.contains("maximum") {
            let most: Int = (age ?? 18) < 18 ? 35 : 48
            let done: Int = facts.minutes(in: FactPeriods.week(now, calendar: calendar), activity: .work, now: now, calendar: calendar)
            let planned: Int = facts.shifts.filter { $0.activity == .work && $0.start > now && FactPeriods.week(now, calendar: calendar).contains($0.start) }.reduce(0) { $0 + $1.minutes }
            let isOver: Bool = done + planned > most * 60
            return reply("\(isOver ? "Oui" : "Non") : \(Formatting.duration(minutes: done + planned)) cette semaine, sur \(most) h au plus.", "Tous tes jobs réunis, planning compris. À vérifier", "age_rules", source: "F1945")
        }
        guard isTwo, asksRight else { return nil }
        if let years = age, years < 18 { return reply("Oui, mais 8 h par jour et 35 h par semaine en tout.", "Avant 18 ans. À vérifier", "age_rules", source: "F1945") }
        return reply("Oui, mais 10 h par jour et 48 h par semaine en tout.", "44 h en moyenne sur 12 semaines. Regarde si ton contrat a une clause d'exclusivité. À vérifier", "age_rules", source: "F1945")
    }

    private func leaveEarly() -> AskAnswer? {
        guard says("partir plus tot", "partir en avance", "finir en avance", "sortir en avance", "finir plus tot", "sortir plus tot"), words.contains("peux") || words.contains("puis") else { return nil }
        let today: [ShiftFact] = AskNight.ahead(facts, now: now, calendar: calendar)
        guard let last = today.max(by: { $0.end < $1.end }) else { return reply("Demande avant de partir.") }
        return reply("Tu finis à \(Formatting.clock(last.end, calendar: calendar)). Demande avant de partir.")
    }

    private func overContract() -> AskAnswer? {
        guard has("contrat", "quota") || says("mes heures"), has("depass"), weekly > 0 else { return nil }
        return AskContext(words: words, folded: folded, facts: facts, now: now, calendar: calendar).contractLeft()
    }

    /// « J'ai une pause aujourd'hui ? » : la longueur du taf du jour répond.
    private func todayBreak() -> AskAnswer? {
        guard has("pause"), words.contains("aujourd") || says("ce soir", "demain"), !words.contains("fait"), !words.contains("pris") else { return nil }
        let wanted: Date = words.contains("demain") ? calendar.date(byAdding: .day, value: 1, to: now) ?? now : now
        guard let shift = facts.shifts.filter({ $0.activity == .work && calendar.isDate($0.start, inSameDayAs: wanted) }).max(by: { $0.end.timeIntervalSince($0.start) < $1.end.timeIntervalSince($1.start) }) else {
            return reply(words.contains("demain") ? "Pas de taf prévu demain." : "Pas de taf prévu aujourd'hui.")
        }
        let length: Int = Int(shift.end.timeIntervalSince(shift.start) / 60)
        let isYoung: Bool = age.map { $0 < 18 } ?? false
        let isDue: Bool = length >= (isYoung ? 270 : 360)
        let time: String = Formatting.duration(minutes: length)
        return reply(isDue ? "Oui, \(isYoung ? 30 : 20) minutes au moins : t'as \(time) de taf." : "Pas obligatoire : t'as \(time) de taf.",
                     isYoung ? "Avant 18 ans, dès 4 h 30. À vérifier" : "Dès 6 h de taf. À vérifier", "breaks")
    }

    /// « Je bosse trop ? » : ta semaine à côté de ta moyenne, sans juger.
    private func workload() -> AskAnswer? {
        guard words.contains("trop"), has("boss", "travail", "taf"), !words.contains("tard"), !words.contains("tot") else { return nil }
        func done(_ offset: Int) -> Int { return facts.minutes(in: FactPeriods.week(now, calendar: calendar, offset: offset), activity: .work, now: now, calendar: calendar) }
        let past: [Int] = (1...4).map { done(-$0) }.filter { $0 > 0 }
        let week: Int = done(0)
        guard !past.isEmpty else { return week > 0 ? reply("\(Formatting.duration(minutes: week)) cette semaine.", nil, "weekly_balance") : nil }
        let usual: Int = past.reduce(0, +) / past.count
        return reply("\(Formatting.duration(minutes: week)) cette semaine, \(Formatting.duration(minutes: usual)) d'habitude.", "Moyenne de tes dernières semaines de taf.", "weekly_balance")
    }

    private func sleep() -> AskAnswer? {
        guard has("dormi", "dors", "sommeil"), words.contains("combien") else { return nil }
        // « Je peux dormir combien de temps ? » : ce qu'il y a avant le prochain créneau.
        if words.contains("peux") || words.contains("reste"), let next = facts.shifts.first(where: { $0.start > now && $0.activity == .work }) {
            let start: String = Formatting.clock(next.start, calendar: calendar)
            if !calendar.isDate(next.start, inSameDayAs: now), next.start.timeIntervalSince(now) > 16 * 3600 { return reply("Large. Tu reprends \(DonneesText.day(next.start, calendar: calendar)) à \(start).", "D'après ton planning dans l'app.") }
            return reply("Tu reprends à \(start), dans \(Formatting.duration(minutes: max(1, Int((next.start.timeIntervalSince(now) / 60).rounded())))).", "Trajet et réveil à enlever.")
        }
        return reply("Je vois ton taf, pas ton sommeil.")
    }

    private func swap() -> AskAnswer? {
        if has("remplac", "echang"), has("collegue", "pote", "quelqu", "copain", "copine", "ami") || words.contains("me") || has("cherch", "trouv"), !has("refus"), !words.contains("qui") {
            return reply("Mettez-vous d'accord, puis demande à ton taf.", "Garde la trace de l'échange dans l'app.", "team_swaps")
        }
        if says("on me demande de", "on me propose de", "ils me demandent de") || (says("reste plus longtemps", "rester plus longtemps") && has("patron", "chef", "manager", "boss", "veut", "veulent")), has("rest", "ven", "remplac", "boss") { return reply("Regarde ce que ça te rapporte avant de répondre.", nil, "last_minute_offer") }
        return nil
    }

    // MARK: Les ennuis

    private func pregnant() -> AskAnswer? {
        guard has("enceinte", "grossesse", "maternite") else { return nil }
        return reply("Rien ne t'oblige à le dire. Une fois ton taf prévenu, t'as une protection contre le licenciement.", "Les rendez-vous obligatoires sont payés comme du taf. À vérifier", source: "F1144")
    }

    private func fired() -> AskAnswer? {
        if says("fait virer", "ete vire", "ete viree", "m a vire", "m ont vire", "m a licencie", "ete licencie", "ete licenciee") {
            return reply("Garde tout par écrit. Ta dernière paie et tes papiers sont à vérifier.", nil, "leaving_job")
        }
        guard has("vire", "licenci", "renvoy"), asksRight || says("me faire virer", "etre vire", "etre viree"), !words.contains("argent"), !has("virement") else { return nil }
        // Pas de raison à donner pendant l'essai, seulement un délai (article L1221-25).
        if has("essai") { return reply("Oui, sans donner de raison, mais en te prévenant avant.", "24 h la première semaine, 48 h le premier mois, puis deux semaines. À vérifier", source: "F1643") }
        if let end = contract?.trialEnd, calendar.startOfDay(for: end) >= calendar.startOfDay(for: now) {
            return reply("Pendant ta période d'essai, oui, en te prévenant avant.", "24 h la première semaine, 48 h le premier mois, puis deux semaines. À vérifier", source: "F1643")
        }
        if let one = contract, LeavingJob.hasTerm(one.kind) {
            return reply("Avant la fin, surtout pour une faute grave.", "Ou avec ton accord. À vérifier", source: "F40")
        }
        return reply("Il faut une vraie raison, et un entretien avant.", "Après la période d'essai. À vérifier", source: "F2835")
    }

    private func badBoss() -> AskAnswer? {
        let isPerson: Bool = has("patron", "chef", "manager", "responsable", "collegue", "gerant")
        guard has("harcel", "humili", "insult") || says("me met la pression", "me mettent la pression", "me parle mal", "me parlent mal", "me manque de respect") || (isPerson && has("crie", "hurle", "engueul", "menace", "rabaiss")) else { return nil }
        return reply("C'est pas normal. Note ce qui se passe, avec les dates, et parles-en à quelqu'un de confiance.",
                     "Si ça se répète, c'est interdit : médecin du travail ou inspection du travail. À vérifier", "notes", source: "F2354")
    }

    // MARK: L'app

    private func aboutTheApp() -> AskAnswer? {
        if says("comment je m appelle", "c est quoi mon prenom", "tu connais mon prenom") { return AskAnswer(text: "Ton prénom se règle dans les Réglages.", basis: nil, understood: true, page: .settings) }
        if says("quel age j ai", "j ai quel age") {
            guard let years = JobPerks.age(birth: birth, on: now, calendar: calendar) else { return reply("Pas noté. Ta date de naissance se règle ici.", nil, "age_rules") }
            return reply("\(years) ans.", nil, "age_rules")
        }
        // « Je suis en CDI ou en CDD ? »
        if says("je suis en", "j ai quoi comme contrat", "c est quoi mon contrat", "quel type de contrat"), words.contains("ou") || has("quoi", "quel"), words.contains("cdd") || words.contains("cdi") || has("contrat") {
            guard let one = facts.contract(on: now, calendar: calendar) else { return AskAnswer(text: "J'ai aucun contrat en cours noté.", basis: nil, understood: true, page: .employment) }
            return AskAnswer(text: "\(one.kind.title), \(Formatting.duration(minutes: Int((one.weeklyHours * 60).rounded()))) par semaine.", basis: "Depuis le \(DonneesText.day(one.start, calendar: calendar)).", understood: true, page: .employment)
        }
        if says("mes donnees", "mes infos"), !has("sauvegard", "export") { return reply("Sur ton téléphone, nulle part ailleurs.", page: .backup) }
        if says("change de telephone", "nouveau telephone", "nouvel iphone", "changer de telephone", "changer d iphone", "change d iphone") { return reply("Fais une sauvegarde ici, puis ouvre le fichier sur le nouveau.", page: .backup) }
        if says("ouvre les reglages", "ouvre reglages", "va dans les reglages", "ou sont les reglages") { return reply("C'est ici.", page: .settings) }
        if says("l app", "l appli", "l application", "ton app"), has("plant", "bug", "rame", "bloque", "crash", "marche pas", "ferme") { return reply("Pardon. Tout ce qui coince est listé ici.", page: .diagnostic) }
        if words.contains("comment"), says("marche l app", "marche l appli", "fonctionne l app", "utiliser l app", "ca marche") { return reply("T'arrives au taf, tes heures se comptent. Le reste, tu me le demandes.", page: .features) }
        if words.contains("comment") || words.contains("ou"), has("supprim", "efface", "enlev"), has("session", "creneau", "heure") { return reply("Glisse la ligne vers la gauche, puis Supprimer.") }
        if has("pas"), words.contains("combien"), says("de pas") { return reply("Je compte tes heures, pas tes pas.") }
        if words.contains("theme") || says("mode sombre", "mode clair", "mode nuit") { return reply("Dans les Réglages.", page: .settings) }
        if has("adresse"), has("taf", "boulot", "travail", "job", "cours", "lycee"), !has("change", "nouvel", "ajout") { return reply("Elle est sur sa fiche, dans Lieux.", page: .places) }
        if has("ajout", "mettre", "enregistr"), words.contains("lieu") || words.contains("adresse") { return reply("Dans Lieux, avec le « + ».", page: .places) }
        return nil
    }
}
