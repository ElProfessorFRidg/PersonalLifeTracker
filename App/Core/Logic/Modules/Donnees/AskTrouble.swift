import Foundation

/// Quand ça coince au taf : caméra, coupure, salaire en liquide, tenue à laver, faute grave, abandon de poste, solde qui n'arrive pas.
/// Service-public, CNIL et Légifrance, lus le 26 décembre 2026. Pur.
struct AskTrouble {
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
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", message: WorkMessageKind? = nil, source: ContratSource? = nil) -> AskAnswer {
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, message: message, source: source)
    }

    private var contract: ContractFact? { return facts.contract(on: now, calendar: calendar) }
    private var atWork: Bool { return has("taf", "travail", "boulot", "job", "patron", "boss", "chef", "employeur", "manager", "magasin", "resto", "cuisine", "caisse") }

    func answer() -> AskAnswer? {
        for one in [cameras, passwords, wayAccident, injury, cash, copyOfContract, uniform, unpaidMoments, studentPermit, graveFault, walkOut, severance, notice, lastPay,
                    parentsTax, fullTime, fewerHours, weekendsOnly, revisionDays, advanceMeaning, holidayMessages, hoursMessage] {
            if let found = one() { return found }
        }
        return nil
    }

    // MARK: Surveillé, blessé

    private func cameras() -> AskAnswer? {
        guard has("camera", "filme", "videosurveill"), atWork || says("on me filme", "me filmer", "je suis filme", "je suis filmee"), !has("achet", "vol") else { return nil }
        return reply("Oui, si on te l'a dit. Mais pas braquées sur toi toute la journée, ni en salle de pause ou au vestiaire.", "Une caisse peut l'être. À vérifier", "",
                     source: ContratSource(title: "La vidéosurveillance au travail, CNIL", url: "https://www.cnil.fr/fr/la-videosurveillance-videoprotection-au-travail"))
    }

    private func passwords() -> AskAnswer? {
        guard says("mot de passe", "mots de passe", "mon code", "mon compte", "mon telephone", "mon insta"), has("patron", "boss", "chef", "employeur", "manager"),
              has("veut", "demande", "exige", "reclame", "fouille", "regarde") else { return nil }
        return reply("Tes comptes et ton téléphone sont à toi. T'as pas à les donner.", "Ta vie privée continue au taf. À vérifier", "",
                     source: ContratSource(title: "Le contrôle au travail, CNIL", url: "https://www.cnil.fr/fr/controle-de-lactivite-des-personnes-employees"))
    }

    private var isHurt: Bool {
        return has("accident") || says("j ai glisse", "je suis tombe", "je suis tombee", "m a renverse", "fait renverser", "je me suis coupe", "je me suis coupee", "je me suis brule", "je me suis brulee", "je me suis fait mal", "je me suis blesse",
                                                                       "je me suis blessee", "me suis casse", "me suis cassee", "me suis coince")
    }

    private func wayAccident() -> AskAnswer? {
        guard isHurt, says("en allant au", "en allant bosser", "en allant travailler", "en rentrant du", "sur le trajet", "sur le chemin", "accident de trajet", "en revenant du"),
              !words.contains("combien") else { return nil }
        return reply("Soigne-toi, puis préviens ton taf sous 24 h : le trajet compte.", "Le détour compte pas toujours. À vérifier", "work_messages", message: .accident, source: sheet("F31881"))
    }

    /// Un jour de taf, « je me suis brûlé » s'est sans doute passé là-bas.
    private var worksToday: Bool {
        return !words.contains("hier") && !words.contains("maison") && LivedShifts.real(facts, calendar: calendar).contains { $0.start <= now && calendar.isDate($0.start, inSameDayAs: now) }
    }

    private func injury() -> AskAnswer? {
        guard isHurt, atWork || facts.running?.activity == .work || worksToday, !words.contains("combien"), !words.contains("quand"), !has("panne", "voiture", "telephone", "caisse", "chute") else { return nil }
        return reply("Soigne-toi, puis préviens ton taf dans la journée, 24 h au plus.", "Même pour une petite coupure : c'est à lui de le déclarer. À vérifier", "work_messages",
                     message: .accident, source: sheet("F171"))
    }

    // MARK: L'argent et les papiers

    private func cash() -> AskAnswer? {
        guard says("en liquide", "en especes", "en cash", "de la main a la main"), has("pay", "salaire", "paie", "patron", "boss") else { return nil }
        return reply("C'est permis jusqu'à \(money(1500)) par mois, avec une fiche de paie.", "Pas de fiche ? C'est pas déclaré. À vérifier", "payslip_check", source: sheet("F10999"))
    }

    private func copyOfContract() -> AskAnswer? {
        let isGiven: Bool = says("rien donne", "pas donne", "pas eu", "pas recu", "jamais recu", "jamais eu", "jamais donne", "toujours pas")
        guard has("contrat", "signe"), isGiven, !has("paie", "paye", "salaire", "planning", "solde", "prime", "conge", "heure") else { return nil }
        let isFixedTerm: Bool = words.contains("cdd") || contract?.kind == .cdd || contract?.kind == .saisonnier
        if isFixedTerm { return reply("Un CDD se donne dans les 2 jours ouvrables après l'embauche.", "Sinon, jusqu'à un mois de salaire pour toi. À vérifier", "contract_journal", source: sheet("F36")) }
        return reply("Demande ta copie par écrit. L'essentiel doit t'être donné dans les 7 jours.", "Poste, horaires, salaire, essai. À vérifier", "contract_journal",
                     source: ContratSource(title: "Les informations à l'embauche", url: "https://entreprendre.service-public.gouv.fr/actualites/A16885"))
    }

    private func uniform() -> AskAnswer? {
        let isOutfit: Bool = has("uniforme", "blouse", "tablier") || says("ma tenue", "la tenue", "tenue de travail", "mes chaussures de securite", "chaussures de securite", "ma tenue de travail")
        if words.contains("securite"), has("chaussure", "casque", "gant"), words.count <= 6, !has("temps") { return reply("C'est à ton patron de te les fournir, gratuitement.", "Dès que ton poste en a besoin. À vérifier", "expenses", source: ContratSource(title: "Code du travail, R4323-95", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000018531306")) }
        guard isOutfit, has("lav", "pay", "charge", "achet", "rembours", "entret", "fourni", "nettoy"), !has("temps", "habill", "change", "oubli") else { return nil }
        return reply("Si elle est obligatoire, c'est à ton patron de la fournir et de payer son lavage.", "Prime, remboursement ou pressing : il choisit. À vérifier", "expenses", source: sheet("F18211"))
    }

    /// « On me fait venir 15 min avant », « la réunion est payée ? »
    private func unpaidMoments() -> AskAnswer? {
        let isEarly: Bool = says("min avant", "minutes avant", "plus tot", "apres la fermeture", "apres ma fin") && says("sans payer", "pas paye", "pas payee", "sans etre paye", "sans etre payee", "non paye", "gratuit", "gratuitement")
        let isMeeting: Bool = has("reunion", "inventaire", "briefing", "brief") && has("pay", "compte") && !words.contains("combien")
        guard isEarly || isMeeting else { return nil }
        return reply("Si on te demande d'être là, c'est du taf, et c'est payé.", "Note ces minutes, elles comptent. À vérifier", "extra_time",
                     source: ContratSource(title: "article L3121-1", url: "https://www.legifrance.gouv.fr/codes/article_lc/LEGIARTI000033020517"))
    }

    private func studentPermit() -> AskAnswer? {
        guard says("titre de sejour", "carte de sejour", "visa etudiant", "visa"), !has("passeport", "voyage", "vacances", "quand", "renouvel") else { return nil }
        return reply("964 h de taf par an avec un titre étudiant, à partir de sa date.", "Moitié du temps légal et autorisation pour un étudiant algérien. À vérifier", "", source: sheet("F2713"))
    }

    // MARK: La fin

    private func graveFault() -> AskAnswer? {
        guard says("faute grave", "faute lourde") else { return nil }
        return reply("Une faute qui empêche de te garder un jour de plus : vol, violence, absences sans raison.", "Ni préavis ni indemnité, mais tes congés pas pris sont payés. À vérifier", "", source: sheet("F1137"))
    }

    private func walkOut() -> AskAnswer? {
        guard says("abandon de poste", "abandonner mon poste", "abandonne mon poste", "plus y aller", "ne plus venir", "plus aller au taf", "plus venir au taf"), !words.contains("quand") else { return nil }
        if let one = contract, one.kind != .cdi {
            return reply("T'es plus payé, et ton contrat court toujours. Mieux vaut trouver un accord.", "Ton patron peut aussi te sanctionner. À vérifier", "leaving_job", source: sheet("F31209"))
        }
        return reply("Mauvais plan : après 15 jours de mise en demeure, ça compte comme une démission.", "Donc en principe pas de chômage. À vérifier", "leaving_job", source: sheet("F31209"))
    }

    /// « Je touche quoi si on me licencie ? », avec ton ancienneté.
    private func severance() -> AskAnswer? {
        guard has("licenci", "vire"), has("touch", "indemnit", "argent", "gagn"), !has("virement") else { return nil }
        guard let one = contract, one.kind == .cdi else {
            return reply("Ta dernière paie et tes congés pas pris.", "L'indemnité de licenciement est pour les CDI. À vérifier", "leaving_job", source: sheet("F987"))
        }
        let months: Int = calendar.dateComponents([.month], from: one.start, to: now).month ?? 0
        if months < 8 { return reply("Ta dernière paie et tes congés pas pris. L'indemnité commence à 8 mois dans la boîte.", "T'y es depuis \(DonneesText.plural(max(0, months), "mois", "mois")). À vérifier", "leaving_job", source: sheet("F987")) }
        return reply("Au moins un quart de mois de salaire par année, plus tes congés pas pris.", "T'y es depuis \(months) mois. Rien pour une faute grave. À vérifier", "leaving_job", source: sheet("F987"))
    }

    /// Le préavis d'un CDI : sa durée, partir plus tôt, démissionner par message.
    private func notice() -> AskAnswer? {
        guard has("preavis", "demission"), !words.contains("cdd"), contract == nil || contract?.kind == .cdi else { return nil }
        let source: ContratSource = sheet("F2883")
        if says("par sms", "par message", "par mail", "par whatsapp", "par telephone", "a l oral", "oralement") {
            return reply("Ça compte, même dit à l'oral. Une lettre signée te protège mieux.", "La lettre est prête. À vérifier", "leaving_job", source: source)
        }
        if has("preavis"), says("plus tot", "pas faire", "sans faire", "eviter", "refuser", "sauter", "raccourcir", "dispense") {
            return reply("Demande-le par écrit. S'il dit oui, tu pars, et les jours pas faits sont pas payés.", "S'il dit non, tu vas au bout. À vérifier", "leaving_job", source: source)
        }
        if has("preavis"), says("combien de temps", "combien de jours", "quelle duree", "dure combien", "c est combien", "combien de semaines", "duree", "preavis combien") {
            return reply("C'est dans ta convention ou ton contrat, souvent un mois.", "La loi fixe pas de durée. À vérifier", "leaving_job", source: source)
        }
        return nil
    }

    private func lastPay() -> AskAnswer? {
        guard has("solde"), says("de tout compte", "mon solde", "le solde"), says("pas donne", "pas eu", "pas recu", "jamais recu", "jamais eu", "toujours pas", "attends"), !has("compte bancaire", "banque", "conge") else { return nil }
        return reply("Il doit être prêt le dernier jour. Réclame-le par écrit, ou va le chercher.", "Il est pas obligé de te l'envoyer. À vérifier", "work_messages", message: .pay, source: sheet("F21789"))
    }

    // MARK: Changer ses heures, les papiers à côté

    private func parentsTax() -> AskAnswer? {
        guard has("parent", "mere", "pere"), has("declar", "rattach", "impot"), !has("quand", "accident") else { return nil }
        return reply("Oui, jusqu'à 21 ans, ou 25 ans si t'es en études. C'est toi qui choisis.", "Ils déclarent alors ce que tu gagnes au-dessus du seuil étudiant. À vérifier", "tax_threshold", source: sheet("F3085"))
    }

    private func fullTime() -> AskAnswer? {
        guard says("temps plein", "temps complet", "a 35h", "35 heures", "un 35h"), has("passer", "veux", "voudrais", "demander", "avoir", "aimerais"), !has("combien", "gagn", "paye", "touch") else { return nil }
        return reply("Demande-le : t'es prioritaire si un poste à temps plein se libère.", "Ton patron doit expliquer un refus. À vérifier", "work_messages", message: .moreHours, source: sheet("F32428"))
    }

    private func fewerHours() -> AskAnswer? {
        guard has("baisser", "reduire", "diminuer") || says("moins d heures", "faire moins", "bosser moins", "travailler moins"), has("heure", "contrat", "bosser", "travailler"),
              has("veux", "voudrais", "peux", "demander", "comment", "aimerais"), !has("combien", "chauff", "facture") else { return nil }
        return reply("Ça se fait par un avenant, si ton patron est d'accord.", "Demande par écrit, avec les heures que tu veux. À vérifier", "work_messages", source: sheet("F32428"))
    }

    private func weekendsOnly() -> AskAnswer? {
        guard says("que le week end", "que le weekend", "que les week ends", "que les weekends", "seulement le week end", "uniquement le week end", "juste le week end", "que le samedi"),
              has("veux", "voudrais", "peux", "aimerais"), has("travailler", "bosser", "taf") else { return nil }
        return reply("Coche tes jours, puis envoie-les à ton taf.", nil, "availability")
    }

    private func revisionDays() -> AskAnswer? {
        guard has("exam", "partiel", "bac"), !has("revis"), !says("dans combien"), says("combien de jours", "j ai droit a", "jours de revision", "jour de revision", "conge examen", "jours pour"), !has("reste", "avant", "quand") || says("combien de jours pour") else { return nil }
        return reply("5 jours de révision, dans le mois avant tes examens.", "Pour un étudiant, par tranche de 60 jours de taf, sans salaire. À vérifier", "job_perks")
    }

    private func advanceMeaning() -> AskAnswer? {
        guard says("c est quoi", "ca veut dire quoi", "difference"), has("acompte", "avance") else { return nil }
        return reply("Une partie de ta paie versée plus tôt, pour des heures déjà faites.", "À partir du 15, ton patron peut pas refuser le premier du mois. À vérifier", "work_messages", message: .advance, source: sheet("F2308"))
    }

    private func holidayMessages() -> AskAnswer? {
        guard says("m ecrit", "m ecrivent", "m appelle", "m appellent", "m envoie des messages", "me contacte", "me harcele de messages"), says("pendant mes conges", "pendant mes vacances", "en vacances", "en conge", "en arret", "pendant mon arret"),
              !words.contains("quand") else { return nil }
        return reply("T'as pas à répondre. Tes congés sont à toi.", "Il peut pas te faire revenir, sauf grosse urgence. À vérifier", "", source: sheet("F12791"))
    }

    private func hoursMessage() -> AskAnswer? {
        guard has("ecris", "redige", "prepare", "envoie", "envoyer", "partage", "transmet"), says("mes heures", "les heures", "mon total d heures", "mes horaires faits"), !has("rappel", "quand", "oubli") else { return nil }
        return reply("Le message est écrit, il reste à l'envoyer.", nil, "share_summary")
    }
}
