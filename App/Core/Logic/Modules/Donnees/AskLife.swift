import Foundation

/// Le dessin qui va avec ce qui arrive.
enum LifeScene: String, CaseIterable, Identifiable {
    case train, snow, fever, rings, candle, pram
    var id: String { return rawValue }
}

/// Ce qui arrive dans la vraie vie : un deuil, un mariage, un train supprimé, la neige, un rhume. Ce que dit la loi, et le message prêt. Pur.
struct AskLife {
    let words: [String]
    let folded: String

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func any(_ list: Set<String>) -> Bool { return !list.isDisjoint(with: words) }

    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", message: WorkMessageKind? = nil, page: AppPage? = nil, source: String? = nil, scene: LifeScene? = nil) -> AskAnswer {
        let known: ContratSource? = source.map { ContratSource(title: "service-public \($0)", url: "https://www.service-public.gouv.fr/particuliers/vosdroits/\($0)") }
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, message: message, page: page, source: known, scene: scene)
    }

    func answer() -> AskAnswer? {
        for one in [loss, wedding, birth, moving, stuck, weather, unwell, exam, cannotCome, calledIn, missingPay, wantsHoliday, wantsThing, saving, bonuses, bankCard, broke, rent, paper, wrongPlan] {
            if let found = one() { return found }
        }
        return nil
    }

    // MARK: Un proche

    private static let parents: Set<String> = ["pere", "mere", "papa", "maman", "parents", "frere", "soeur", "mari", "femme", "conjoint", "conjointe", "compagnon", "compagne"]
    private static let children: Set<String> = ["enfant", "fils", "fille", "bebe"]
    private static let others: Set<String> = ["mamie", "papi", "papy", "mami", "mamy", "oncle", "tante", "cousin", "cousine", "ami", "amie", "pote"]

    /// « Ma grand-mère est morte », « j'ai un enterrement vendredi ».
    private func loss() -> AskAnswer? {
        let isFuneral: Bool = has("enterrement", "obseque", "funerail") || any(["deces", "deuil"])
        let isDeath: Bool = any(["mort", "morte", "decede", "decedee"]) || says("a perdu", "ai perdu") && (any(AskLife.parents) || any(AskLife.others))
        let isGrand: Bool = has("grand") || any(AskLife.others)
        guard isFuneral || isDeath && (isGrand || any(AskLife.parents) || any(AskLife.children)) else { return nil }
        let text: String
        if isGrand {
            text = "Courage à toi. La loi ne prévoit rien pour ce proche, mais ta convention peut donner un jour."
        } else if any(AskLife.children) {
            text = "Courage à toi. T'as droit à 12 jours au moins, payés."
        } else if any(AskLife.parents) {
            text = "Courage à toi. T'as droit à 3 jours, payés."
        } else {
            text = "Courage à toi. C'est 3 jours payés pour un parent, un frère, une sœur ou ton conjoint."
        }
        return reply(text, "Ta convention peut en donner plus. À vérifier", "leave", source: "F2278", scene: .candle)
    }

    /// « Je me marie », « j'ai droit à combien de jours pour mon pacs ? »
    private func wedding() -> AskAnswer? {
        guard says("je me marie", "je vais me marier", "mon mariage", "on se marie", "je me pacse", "on se pacse", "mon pacs", "me pacser") else { return nil }
        return reply("Félicitations ! T'as droit à 4 jours, payés, en plus de tes congés.", "Ta convention peut en donner plus. À vérifier", "leave", source: "F34154", scene: .rings)
    }

    /// « Ma femme accouche », « je suis papa ».
    private func birth() -> AskAnswer? {
        guard has("accouch") || says("je suis papa", "je vais etre papa", "je deviens papa", "mon bebe est ne", "ma fille est nee", "mon fils est ne", "conge de naissance", "conge naissance") else { return nil }
        return reply("Félicitations ! 3 jours de congé de naissance, payés, puis le congé paternité.", "À vérifier", "leave", source: "F2266", scene: .pram)
    }

    /// « Je peux avoir un jour pour déménager ? »
    private func moving() -> AskAnswer? {
        guard has("demenag"), has("jour", "conge", "absen"), has("droit", "avoir", "prendre", "peux", "combien", "pose") || says("j ai un jour", "j ai des jours", "j ai combien") else { return nil }
        return reply("La loi ne le prévoit pas. Ta convention, parfois : un ou deux jours payés.", "Sinon, demande un jour libre. À vérifier", "work_messages", message: .dayOff, source: "F33902")
    }

    /// « Je peux pas venir » : sans raison donnée, l'important est de le dire tôt.
    private func cannotCome() -> AskAnswer? {
        guard says("peux pas venir", "pourrai pas venir", "peux pas aller au taf", "peux pas aller bosser", "peux pas y aller", "peux plus venir", "peux pas aller travailler") else { return nil }
        return reply("Dis-le tout de suite, le message est prêt.", "Malade ? Choisis « Malade » dans le message.", "work_messages", message: .dayOff)
    }

    // MARK: Les sous

    /// « On m'a appelé pour bosser ce soir ».
    private func calledIn() -> AskAnswer? {
        guard says("on m a rappele", "on m a rappelee", "ils m ont rappele", "ils m ont rappelee", "on m a appelee", "on m a appele", "ils m ont appele", "on me rappelle", "on m appelle", "ils m appellent", "mon chef m a appele", "ma cheffe m a appele", "on m a demande de venir", "ils me demandent de venir"), has("boss", "taf", "travail", "ven", "remplac", "repos") else { return nil }
        return reply("Regarde ce que ça te rapporte avant de répondre.", "T'as le droit de dire non si c'est pas à ton planning. À vérifier", "last_minute_offer")
    }

    /// « Il manque un dimanche sur ma paie ».
    private func missingPay() -> AskAnswer? {
        guard words.contains("manque") || words.contains("manquent"), has("paie", "paye", "fiche", "bulletin", "salaire"), (!words.contains("combien") && !words.contains("pour") && words.contains { $0.first?.isNumber ?? false }) || has("heure", "jour", "prime", "major", "ferie", "nuit") || words.contains(where: { DonneesText.weekdays.contains($0) }) else { return nil }
        return reply("Compare avec les heures que t'as notées. Le message est prêt.", "T'as 3 ans pour réclamer. À vérifier", "work_messages", message: .pay)
    }

    /// « Je veux partir en vacances en août ».
    private func wantsHoliday() -> AskAnswer? {
        guard says("je veux partir", "je voudrais partir", "j aimerais partir", "on veut partir", "je pars", "je peux partir", "on peut partir", "je veux des", "je voudrais des", "je veux mes", "je voudrais mes"), has("vacance", "conge"), !words.contains("combien"), !has("euro", "balle", "arret", "malad"), !folded.contains("€") else { return nil }
        // « Je pars en vacances demain » : c'est décidé, il reste à le noter.
        if says("je pars"), words.contains("demain") || words.contains("soir") || words.contains("aujourd") { return reply("Profite. Écris « en congé jusqu'au 28 », je le note.", nil, "leave") }
        return reply("Demande-les tôt, le message est prêt.", nil, "work_messages", message: .leave)
    }

    /// « Je veux acheter un iPhone », sans le prix.
    private func wantsThing() -> AskAnswer? {
        guard says("je veux acheter", "je voudrais acheter", "j aimerais acheter", "je veux m acheter", "je vais acheter", "je veux me payer"), !folded.contains(where: { $0.isNumber }) else { return nil }
        return reply("Combien ? Donne le prix, je te le dis en heures de taf.", nil, "price_tag")
    }

    /// « Comment économiser ? »
    private func saving() -> AskAnswer? {
        guard words.contains("comment"), has("economis", "epargn") || says("mettre de cote", "mettre de l argent de cote") else { return nil }
        return reply("Mets une somme de côté le jour de la paie, avant le reste. Dis-moi « mets 50 de côté ».", nil, "savings")
    }

    /// « Combien de primes en décembre ? »
    private func bonuses() -> AskAnswer? {
        guard words.contains("primes"), words.contains("combien") || has("prochain"), !has("activite") else { return nil }
        return reply("Tes dimanches et fériés qui paient plus sont là.", nil, "premium_planner")
    }

    /// Une carte bancaire n'a rien à faire dans l'app.
    private func bankCard() -> AskAnswer? {
        guard says("carte bancaire", "carte bleue", "code de carte", "ma cb"), !has("perdu", "vole") else { return nil }
        return reply("Je garde pas ça ici, laisse-la dans ton app de banque.")
    }

    /// « J'ai plus d'argent », « je suis à sec ».
    private func broke() -> AskAnswer? {
        guard says("j ai plus d argent", "plus un rond", "plus de sous", "j ai plus rien sur mon compte", "je suis a sec", "je suis fauche", "je suis fauchee", "je suis en galere d argent") else { return nil }
        return reply("Demande un acompte : la moitié de ta paie du mois, après 15 jours de taf.", "Une fois par mois, on peut pas te le refuser si t'es payé au mois. À vérifier", "work_messages", message: .advance)
    }

    /// « Mon loyer est de 400 euros », « j'ai payé mon loyer ».
    private func rent() -> AskAnswer? {
        guard words.contains("loyer"), !has("rest", "apres", "combien", "quand") else { return nil }
        if words.contains(where: { $0.contains { $0.isNumber } }) { return reply("Dis-moi « loyer 400 par mois », il est compté tout seul.", nil, "subscriptions") }
        return reply("Ton loyer se note dans tes abonnements, une fois pour toutes.", nil, "subscriptions")
    }

    /// « Fais-moi un PDF de mes heures ».
    private func paper() -> AskAnswer? {
        guard words.contains("pdf") || has("imprim"), !has("cv", "fiche", "bulletin", "contrat") else { return nil }
        if has("planning", "semaine", "horaire") { return reply("Ta semaine est prête à partager, puis Imprimer.", page: .shareWeek) }
        return reply("Choisis la période, ton PDF est prêt à envoyer.", nil, "proof_pack")
    }

    /// « Mon planning est faux ».
    private func wrongPlan() -> AskAnswer? {
        guard has("planning", "horaires"), has("faux", "fausse", "erreur", "mauvais", "incorrect"), !has("paie", "paye") else { return nil }
        return reply("Redis-moi le bon créneau, comme « samedi 14h 18h », ou touche-le dans Planning.")
    }

    // MARK: Pour venir

    private static let rides: Set<String> = ["train", "trains", "bus", "metro", "metros", "rer", "tram", "tramway", "car", "ter"]

    /// « Mon train est supprimé », « grève demain », « j'ai raté mon bus ».
    private func stuck() -> AskAnswer? {
        let isRide: Bool = any(AskLife.rides) || has("transport", "sncf", "ratp")
        let isStrike: Bool = has("greve") && !has("droit", "faire", "fais")
        // « Y a grève demain, je fais quoi ? » : celle des autres, pas la tienne.
        if has("greve"), says("y a greve", "il y a greve", "c est la greve", "jour de greve"), says("je fais quoi", "je fais comment", "quoi faire", "comment je fais", "comment faire") {
            return reply("Préviens-les dès que tu sais, le message est prêt.", "Le temps manqué n'est pas payé. À vérifier", "work_messages", message: .late, source: "F21019", scene: .train)
        }
        if has("greve"), has("droit", "faire", "fais") {
            return reply("Oui, dès qu'au moins deux salariés demandent la même chose. Sans prévenir avant.", "On peut pas te sanctionner, mais le temps de grève n'est pas payé. À vérifier", "age_rules", source: "F117")
        }
        guard isStrike || isRide && has("supprim", "annul", "rate", "loupe", "manque", "bloque", "panne", "retard"), !words.contains("quand"), !has("prix", "abonnement") else { return nil }
        if isStrike { return reply("Préviens-les dès que tu sais, le message est prêt.", "Tu risques rien si tu préviens, mais le temps manqué n'est pas payé. À vérifier", "work_messages", message: .late, source: "F21019", scene: .train) }
        return reply("Préviens-les, le message est prêt.", "Garde la preuve : une capture de l'appli suffit souvent.", "work_messages", message: .late, scene: .train)
    }

    /// « Il neige, je peux pas venir ».
    private func weather() -> AskAnswer? {
        if says("il neige", "il va neiger", "de la neige"), !has("ven", "aller", "bloqu", "route", "taf", "boulot", "travail", "boss") { return reply("J'ai pas la météo.", nil, "") }
        guard has("neige", "verglas", "tempete", "inondation", "inonde", "orage", "intemperie"), has("ven", "aller", "bloqu", "route", "rouler", "taf", "boulot", "travail", "boss", "coince") else { return nil }
        return reply("Préviens-les. Si c'est vraiment impossible de venir, c'est pas une faute.", "Le temps manqué n'est pas forcément payé. À vérifier", "work_messages", message: .late, source: "F17047", scene: .snow)
    }

    // MARK: Pas en forme

    /// « J'ai de la fièvre », « je suis enrhumé ».
    private func unwell() -> AskAnswer? {
        let isIll: Bool = has("fievre", "enrhum", "grippe", "gastro", "covid", "angine", "vomi", "nausee") || says("mal a la gorge", "mal au ventre", "mal a la tete", "une migraine", "mal aux dents")
        guard isIll, !has("vaccin"), !words.contains("combien") else { return nil }
        return reply("Soigne-toi. Si tu peux pas venir, préviens-les maintenant.", "Un arrêt s'envoie sous 48 h.", "work_messages", message: .sick, scene: .fever)
    }

    /// « J'ai un contrôle vendredi, je peux pas bosser ».
    private func exam() -> AskAnswer? {
        guard has("controle", "examen", "partiel", "interro", "exam", "bac", "oral"), says("peux pas", "pourrai pas", "pourrais pas"), has("boss", "taf", "ven", "travail") else { return nil }
        return reply("Demande ta journée au plus tôt, le message est prêt.", nil, "work_messages", message: .dayOff)
    }
}
