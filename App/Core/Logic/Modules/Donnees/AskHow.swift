import Foundation

/// « Comment je note une dépense ? » : la phrase à écrire, prête à remplir. Pur.
enum AskHow {
    struct Recipe: Equatable {
        /// Un de ces débuts de mots doit être dans la question.
        let topics: [String]
        /// Et un de ceux-là, si la liste n'est pas vide.
        let verbs: [String]
        let example: String
        let moduleID: String
    }

    private static let adding: [String] = ["ajout", "rajout", "not", "met", "enregistr", "ecri", "rentr", "saisi", "cree", "creer", "compt"]
    private static let changing: [String] = ["chang", "corrig", "modifi", "rectifi"]

    /// Le premier qui convient. Du plus précis au plus large.
    static let recipes: [Recipe] = [
        Recipe(topics: ["pourboire"], verbs: [], example: "5 € de pourboire", moduleID: "tips"),
        Recipe(topics: ["abonnement"], verbs: adding, example: "Spotify 5,99 par mois", moduleID: "subscriptions"),
        Recipe(topics: ["remplac"], verbs: adding, example: "je remplace Léa samedi 10h-18h", moduleID: "replacements"),
        Recipe(topics: ["pause"], verbs: adding + changing, example: "30 min de pause hier", moduleID: "breaks"),
        Recipe(topics: ["retard"], verbs: adding, example: "10 min de retard", moduleID: "delay_log"),
        Recipe(topics: ["depense", "frais", "achat"], verbs: adding, example: "12 € kebab", moduleID: "expenses"),
        Recipe(topics: ["dette"], verbs: [], example: "Paul me doit 20 €", moduleID: "debts"),
        Recipe(topics: ["devoir", "dm", "controle"], verbs: adding, example: "DM de maths pour lundi", moduleID: "homework"),
        Recipe(topics: ["matiere", "moyenne"], verbs: adding, example: "14 en maths", moduleID: "grades"),
        Recipe(topics: ["rappel"], verbs: adding, example: "rappelle-moi d'appeler Léa demain 14h", moduleID: "todos"),
        Recipe(topics: ["rendez", "rdv"], verbs: adding, example: "dentiste mardi 15h", moduleID: "appointments"),
        Recipe(topics: ["conduite"], verbs: adding, example: "conduite mardi 14h", moduleID: "driving_licence"),
        Recipe(topics: ["contact", "numero"], verbs: adding, example: "Karim 06 12 34 56 78", moduleID: "work_contacts"),
        Recipe(topics: ["objectif"], verbs: adding, example: "objectif 500 € pour le permis", moduleID: "savings"),
        Recipe(topics: ["candidature"], verbs: adding, example: "j'ai postulé chez Fnac", moduleID: "job_hunt"),
        Recipe(topics: ["taux", "salaire"], verbs: changing, example: "je gagne 12,80 de l'heure", moduleID: "pay"),
        Recipe(topics: ["contrat"], verbs: changing, example: "mon contrat passe à 20h", moduleID: "employment"),
        Recipe(topics: ["heure", "session"], verbs: changing, example: "hier j'ai fini à 18h", moduleID: "voice_corrections"),
        Recipe(topics: ["heures"], verbs: adding, example: "hier 14h-18h", moduleID: "missing_hours"),
        Recipe(topics: ["creneau", "shift", "service"], verbs: adding, example: "samedi 10h-18h", moduleID: "planning_text")
    ]

    static func answer(_ words: [String], folded: String) -> AskAnswer? {
        guard words.first == "comment", words.count <= 9, !words.contains("s"), !words.contains("combien"), !words.contains("sup") else { return nil }
        let text: String = " " + folded + " "
        guard [" comment je ", " comment j ", " comment on ", " comment faire ", " comment ajouter ", " comment noter ", " comment changer ", " comment corriger ", " comment modifier ", " comment mettre "].contains(where: { text.hasPrefix($0) }) else { return nil }
        if DonneesText.hasStem(words, ["echang", "swap"]) {
            return said("j'échange samedi contre dimanche", "shift_swaps")
        }
        if DonneesText.hasStem(words, ["point", "badg", "demarr"]) {
            return AskAnswer(text: "Dis « j'arrive » en arrivant, « j'ai fini » en partant.", basis: nil, understood: true, moduleID: "", example: "j'arrive")
        }
        if DonneesText.hasStem(words, ["previen", "prevenir"]), DonneesText.hasStem(words, ["chef", "patron", "manager", "taf", "boulot", "responsable"]) {
            return AskAnswer(text: "Choisis ce que tu veux dire, il est déjà écrit.", basis: nil, understood: true, moduleID: "work_messages")
        }
        if DonneesText.hasStem(words, ["cours"]), DonneesText.hasStem(words, adding) {
            return AskAnswer(text: "Une photo de ton emploi du temps suffit.", basis: nil, understood: true, moduleID: "school_timetable")
        }
        if text.contains(" de cote ") { return said("mets 20 € de côté", "savings") }
        if text.contains(" mes notes "), DonneesText.hasStem(words, adding) { return said("14 en maths", "grades") }
        if words.contains("lieu"), DonneesText.hasStem(words, changing), !DonneesText.hasStem(words, ["ajout"]) {
            return AskAnswer(text: "Touche la session, puis « Lieu ».", basis: nil, understood: true, moduleID: "")
        }
        // « Comment je gagne plus ? »
        if text.contains(" gagne plus ") || text.contains(" gagner plus ") {
            return AskAnswer(text: "Demande plus d'heures, le message est prêt.", basis: nil, understood: true, moduleID: "work_messages", message: .moreHours)
        }
        guard let found = recipes.first(where: { (one: Recipe) -> Bool in
            DonneesText.hasStem(words, one.topics) && (one.verbs.isEmpty || DonneesText.hasStem(words, one.verbs))
        }) else { return nil }
        return said(found.example, found.moduleID)
    }

    private static func said(_ example: String, _ moduleID: String) -> AskAnswer {
        return AskAnswer(text: "Écris « \(example) ».", basis: nil, understood: true, moduleID: moduleID, example: example)
    }
}
