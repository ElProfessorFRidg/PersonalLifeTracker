import Foundation

/// Les questions d'un salarié à temps plein, qui n'est pas forcément étudiant : impôts, congés de parent, clause, convention, boîte qui ferme. Pur.
struct AskSalaried {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar
    var birth: Date? = nil

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", message: WorkMessageKind? = nil, page: AppPage? = nil, source: String? = nil) -> AskAnswer {
        let known: ContratSource? = source.map { ContratSource(title: "service-public \($0)", url: AskRights.site + $0) }
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, message: message, page: page, source: known)
    }

    /// Un vrai temps plein sans rien qui dise des études : le seuil fiscal des étudiants ne le concerne pas.
    static func isPlain(_ facts: AppFacts, age: Int?, now: Date, calendar: Calendar) -> Bool {
        guard let contract = facts.contract(on: now, calendar: calendar), contract.weeklyHours >= 30, contract.kind != .apprentissage, contract.kind != .stage else { return false }
        if let age = age, age > 25 { return true }
        let studies: Bool = facts.places.contains { $0.type == .cours } || facts.shifts.contains { $0.activity == .education } || facts.sessions.contains { $0.activity == .education }
        return !studies
    }

    func answer() -> AskAnswer? {
        for one in [tax, paternity, maternity, sickChild, wedding, raise, seniorityBonus, sharing, yearlyTalk, nonCompete, agreement, closing, noticeOfChange, forced] {
            if let found = one() { return found }
        }
        return nil
    }

    private func tax() -> AskAnswer? {
        guard has("impot") || words.contains("imposable"), !has("source", "taux", "parent", "stage", "fiche", "net"),
              AskSalaried.isPlain(facts, age: JobPerks.age(birth: birth, on: now, calendar: calendar), now: now, calendar: calendar) else { return nil }
        return AskAnswer(text: "Ça se calcule sur ton année entière et ton foyer.", basis: "Le simulateur officiel te donne le montant. À vérifier", understood: true, moduleID: "",
                         source: ContratSource(title: "impots.gouv.fr", url: "https://www.impots.gouv.fr/simulateurs"))
    }

    private func paternity() -> AskAnswer? {
        guard has("paternite") else { return nil }
        return reply("25 jours, après les 3 jours de naissance. Les 4 premiers sont obligatoires.", "Depuis juillet 2026, un ou deux mois de plus sont possibles. À vérifier", "leave", source: "F3156")
    }

    private func maternity() -> AskAnswer? {
        guard has("maternite"), has("conge", "duree", "combien", "semaine") else { return nil }
        return reply("16 semaines pour un premier ou un deuxième enfant : 6 avant, 10 après.", "26 au troisième. À vérifier", "leave", source: "F2265")
    }

    /// « Enfant malade » : ses jours à lui, pas un arrêt de travail pour toi.
    private func sickChild() -> AskAnswer? {
        guard has("malad", "fievre"), !Set(words).isDisjoint(with: ["enfant", "enfants", "fils", "fille", "bebe", "gosse", "gamin", "gamine"]) else { return nil }
        return reply("3 jours par an. 5 s'il a moins d'un an, ou si t'en as trois.", "Pas payés par la loi, parfois par ta convention. Demande un certificat au médecin. À vérifier", "work_messages", message: .dayOff, source: "F151")
    }

    private func wedding() -> AskAnswer? {
        guard has("mariage", "pacs"), has("conge", "jour", "droit"), !says("mon mariage", "mon pacs", "quel jour") else { return nil }
        if !Set(words).isDisjoint(with: ["fils", "fille", "enfant"]) { return reply("Un jour pour le mariage de ton enfant.", "Ta convention peut en donner plus. À vérifier", "leave", source: "F35134") }
        if !Set(words).isDisjoint(with: ["frere", "soeur", "cousin", "cousine", "ami", "amie", "pote"]) { return nil }
        return reply("4 jours pour ton mariage ou ton pacs, payés, en plus de tes congés.", "Ta convention peut en donner plus. À vérifier", "leave", source: "F34154")
    }

    private func raise() -> AskAnswer? {
        guard has("augment"), words.contains("quand"), !folded.contains(where: { $0.isNumber }), !has("prix", "loyer") else { return nil }
        return reply("Payé au SMIC, tu montes avec lui le 1er janvier. Sinon, ça se demande.", "À vérifier", source: "F2300")
    }

    private func seniorityBonus() -> AskAnswer? {
        guard has("anciennete"), has("prime", "conge") else { return nil }
        return reply("Pas obligatoire. Regarde ta convention, beaucoup en prévoient après quelques années.", "À vérifier", page: .employment)
    }

    private func sharing() -> AskAnswer? {
        guard has("interessement") || words.contains("participation") && !has("frais", "loyer") else { return nil }
        return reply("La participation est obligatoire dès 50 salariés, si la boîte fait un bénéfice.", "L'intéressement, c'est ta boîte qui choisit. À vérifier", source: "F2141")
    }

    private func yearlyTalk() -> AskAnswer? {
        guard says("entretien annuel", "entretien professionnel", "entretien pro", "entretien de parcours", "entretien d evaluation"), !words.contains(where: { DonneesText.weekdays.contains($0) || $0 == "demain" || $0 == "le" }) else { return nil }
        return AskAnswer(text: "Un entretien sur ton parcours : la première année, puis tous les 4 ans.", basis: "Celui de chaque année, ta boîte le fait si elle veut. À vérifier", understood: true, moduleID: "",
                         source: ContratSource(title: "service-public F32040", url: "https://entreprendre.service-public.gouv.fr/vosdroits/F32040"))
    }

    private func nonCompete() -> AskAnswer? {
        guard says("non concurrence") else { return nil }
        return reply("Elle ne vaut que limitée en durée et en zone, pour un métier précis, et payée.", "L'argent tombe après ton départ. À vérifier", source: "F1910")
    }

    /// « Ma convention, c'est laquelle ? »
    private func agreement() -> AskAnswer? {
        guard words.contains("convention"), !words.contains("stage"), words.contains("laquelle") || words.contains("quelle") || says("ma convention collective", "trouver ma convention") else { return nil }
        return reply("Son numéro est sur ta fiche de paie, à côté de IDCC.", nil, page: .employment)
    }

    private func closing() -> AskAnswer? {
        guard says("ma boite ferme", "mon taf ferme", "ma boite coule", "l entreprise ferme", "liquidation", "redressement judiciaire", "mon magasin ferme", "le magasin ferme definitivement"), !says("a quelle heure"),
              !words.contains(where: { DonneesText.weekdays.contains($0) }) else { return nil }
        return AskAnswer(text: "Garde tes heures et tes fiches. Si elle peut plus payer, l'AGS verse tes salaires dus.", basis: "En redressement ou en liquidation. À vérifier", understood: true, moduleID: "leaving_job",
                         source: ContratSource(title: "service-public F31409", url: "https://entreprendre.service-public.gouv.fr/vosdroits/F31409"))
    }

    /// « Changement de planning, quel délai ? »
    private func noticeOfChange() -> AskAnswer? {
        guard words.contains("delai") || says("delai de prevenance"), has("planning", "horaire", "prevenance") else { return nil }
        let isPartTime: Bool = (facts.contract(on: now, calendar: calendar)?.weeklyHours ?? 0) < 35
        return reply(isPartTime ? "7 jours ouvrés avant un changement. 3 au moins si un accord le prévoit." : "7 jours avant un changement, sauf accord dans ta boîte.", isPartTime ? "Temps partiel. À vérifier" : "Temps plein. À vérifier", "notice_check", source: isPartTime ? "F876" : "F1911")
    }

    /// « On me force à venir » : ce qui se refuse, et ce qui ne se refuse pas.
    private func forced() -> AskAnswer? {
        guard says("me force", "me forcent", "m oblige", "m obligent", "je suis oblige de venir", "je suis obligee de venir"), has("ven", "boss", "travail", "rest", "taf") else { return nil }
        let isPartTime: Bool = (facts.contract(on: now, calendar: calendar)?.weeklyHours ?? 0) < 35
        if isPartTime { return reply("Prévenu moins de 3 jours avant, tu peux refuser des heures en plus.", "Temps partiel. À vérifier", "last_minute_offer", source: "F2391") }
        return reply("Des heures sup se refusent difficilement, sauf si on te prévient trop tard.", "Temps plein. À vérifier", "last_minute_offer", source: "F2391")
    }
}
