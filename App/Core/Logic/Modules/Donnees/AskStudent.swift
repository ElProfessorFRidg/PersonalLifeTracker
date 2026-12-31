import Foundation

/// Les questions de lycéen et d'étudiant : permis, pass Culture, stage, cours particuliers, le prochain contrôle. Pur.
struct AskStudent {
    let words: [String]
    let folded: String
    let facts: AppFacts
    let now: Date
    let calendar: Calendar

    private func has(_ stems: String...) -> Bool { return DonneesText.hasStem(words, stems) }
    private func says(_ parts: String...) -> Bool { return parts.contains { (" " + folded + " ").contains(" \($0) ") } }
    private func reply(_ text: String, _ basis: String? = nil, _ moduleID: String = "", source: String? = nil) -> AskAnswer {
        let known: ContratSource? = source.map { ContratSource(title: "service-public \($0)", url: AskRights.site + $0) }
        return AskAnswer(text: text, basis: basis, understood: true, moduleID: moduleID, source: known)
    }

    /// Des cours, et aucun taf : « je finis à quelle heure demain ? » parle des cours.
    static func isOnlyStudent(_ facts: AppFacts, classes: [ClassSlot]) -> Bool {
        if !facts.contracts.isEmpty || facts.places.contains(where: { $0.type == .taf }) || facts.shifts.contains(where: { $0.activity == .work }) { return false }
        return !classes.isEmpty || facts.shifts.contains(where: { $0.activity == .education }) || facts.places.contains(where: { $0.type == .cours })
    }

    /// La même question, « en cours » ajouté quand rien ne dit de quoi on parle.
    static func said(_ words: [String], facts: AppFacts, classes: [ClassSlot]) -> [String] {
        let turned: [String] = words.map { $0 == "sors" ? "finis" : $0 }
        guard !Set(turned).isDisjoint(with: ["commence", "finis", "horaires"]), Set(turned).isDisjoint(with: ["ai", "cours", "taf", "boulot", "travail", "contrat", "stage"]), isOnlyStudent(facts, classes: classes) else { return words }
        return turned + ["en", "cours"]
    }

    func answer() -> AskAnswer? {
        return driving() ?? culture() ?? internship() ?? tutoring() ?? nextTest() ?? nerves() ?? sitting() ?? broke()
    }

    private func driving() -> AskAnswer? {
        let isPrice: Bool = words.contains("combien") || has("prix", "coute", "cout", "tarif", "cher")
        // « Le code c'est combien » : pas celui du casier ni de la carte.
        if words.contains("code"), isPrice || says("code de la route"), !has("casier", "carte", "alarme", "wifi", "coffre", "porte", "promo", "caisse", "travail", "ape", "lecon") {
            return reply("L'examen du code coûte 30 €, à repayer si tu le rates.", "Hors auto-école. À vérifier", Driving.moduleID, source: "F33694")
        }
        guard words.contains("permis"), !has("moto", "scooter", "bateau", "sejour", "a1", "a2") else { return nil }
        if isPrice, has("coute", "cout", "prix", "tarif", "cher") || says("le permis c est combien", "combien le permis") { return reply("Ça change d'une auto-école à l'autre. L'examen du code, lui, coûte 30 €.", "À vérifier", Driving.moduleID, source: "F2828") }
        if says("quel age", "a 15 ans", "a 16 ans", "a 17 ans", "des 17 ans", "des 16 ans") { return reply("Le permis s'obtient dès 17 ans. Tu peux commencer à 16 ans, 15 en conduite accompagnée.", "À vérifier", Driving.moduleID, source: "F31901") }
        return nil
    }

    private func culture() -> AskAnswer? {
        guard says("pass culture") else { return nil }
        return reply("50 € à 17 ans et 150 € à 18 ans, à dépenser avant tes 21 ans.", "Sur l'app pass Culture. À vérifier", source: "F34959")
    }

    private func internship() -> AskAnswer? {
        guard words.contains("stage") else { return nil }
        if words.contains("convention") { return reply("Ton école la fournit. Elle se signe avant ton premier jour.", "Sans elle, le stage ne peut pas commencer. À vérifier", "internship_log", source: "F16734") }
        if has("cherche", "trouver", "trouve") { return reply("Note chaque candidature, je te dis quand relancer.", nil, "job_hunt") }
        return nil
    }

    private func tutoring() -> AskAnswer? {
        guard says("cours particuliers", "cours particulier", "donne des cours", "donner des cours", "soutien scolaire", "auto entrepreneur", "autoentrepreneur", "micro entrepreneur") || !Set(words).isDisjoint(with: ["urssaf", "siret", "acre"]) else { return nil }
        if has("entrepreneur", "autoentrepreneur") || !Set(words).isDisjoint(with: ["urssaf", "siret", "acre"]) { return reply("Compte tes heures ici. Ce que tu gagnes se déclare sur autoentrepreneur.urssaf.fr.", "Chaque mois ou chaque trimestre. À vérifier") }
        if words.contains(where: { $0.hasSuffix("h") && $0.count > 1 }) { return nil }
        return AskAnswer(text: "C'est un taf : ajoute-le dans Emploi, avec ton tarif de l'heure.", basis: nil, understood: true, moduleID: "", page: .employment)
    }

    private func nextTest() -> AskAnswer? {
        guard has("controle", "interro", "partiel", "evaluation"), words.contains("quand") || words.contains("prochain") || words.contains("prochaine"), !has("identite", "technique") else { return nil }
        var answer: AskAnswer = reply("Aucun de noté.", nil, "homework")
        answer.example = "contrôle de maths jeudi"
        return answer
    }

    private func sitting() -> AskAnswer? {
        guard says("baby sitting", "babysitting", "garde d enfants"), words.contains("combien") || has("tarif", "prix"), !words.contains("ai"),
              let smic = SmicReference.hourlyGross(on: now, calendar: calendar) else { return nil }
        return reply("Au moins le SMIC : \(WorkMessage.euros(NSDecimalNumber(decimal: smic * 100).intValue)) brut de l'heure.", "Déclaré par les parents. À vérifier", source: "F142")
    }

    private func broke() -> AskAnswer? {
        guard says("besoin d argent", "besoin de thunes", "besoin de sous", "me faire de l argent", "gagner plus", "plus d argent"), !words.contains("combien") else { return nil }
        if AskStudent.isOnlyStudent(facts, classes: []) { return reply("Un job à côté ? Note tes candidatures, je te dis quand relancer.", nil, "job_hunt") }
        var answer: AskAnswer = reply("Combien ? Je te dis en combien d'heures de taf tu l'as.")
        answer.example = "je veux gagner 200 €"
        return answer
    }

    private func nerves() -> AskAnswer? {
        guard has("stress", "peur", "angoiss"), has("bac", "exam", "controle", "partiel", "oral", "brevet", "concours") else { return nil }
        return reply("Une chose à la fois : une fiche, une pause, et tu recommences.", "Si ça te prend la tête tous les jours, parles-en à quelqu'un.", "flashcards")
    }
}
