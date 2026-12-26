import Foundation

/// Les questions prêtes, celles du moment d'abord : la fin quand tu bosses, demain le soir, la paie en fin de mois. Pur.
enum AskMoment {
    static func suggestions(isWorking: Bool, now: Date, calendar: Calendar, limit: Int = 6) -> [String] {
        let hour: Int = calendar.component(.hour, from: now)
        let weekday: Int = calendar.component(.weekday, from: now)
        let day: Int = calendar.component(.day, from: now)
        let length: Int = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        var first: [String] = []
        if isWorking { first += ["Je finis à quelle heure ?", "J'ai droit à une pause ?"] }
        if hour >= 17 || hour < 4 { first += ["J'ai quoi demain ?", "Je me lève à quelle heure demain ?"] }
        if hour >= 20 || hour < 4 { first.append("Je me couche à quelle heure ?") }
        if day > length - 6 || day <= 5 { first += ["C'est quand la paie ?", "Combien je vais gagner ce mois-ci ?"] }
        // Du jeudi au samedi midi, on pense au week-end. Le dimanche, à la semaine d'après.
        if weekday == 5 || weekday == 6 { first.append("Je suis libre samedi ?") }
        if weekday == 1 || weekday >= 5 { first.append("J'ai quoi la semaine prochaine ?") }
        // « Je finis à quelle heure ? » ne sert à rien chez toi.
        let rest: [String] = AskRules.suggestions.filter { !first.contains($0) && (isWorking || $0 != "Je finis à quelle heure ?") }
        return Array((first + rest).prefix(limit))
    }

    /// Ce qu'on demande juste après : « Je bosse demain ? » puis « Je me lève à quelle heure demain ? ».
    private static let chains: [(stems: [String], next: [String])] = [
        (["malade", "arret"], ["Combien je touche si je suis malade ?", "Je bosse quand ?"]),
        (["accident"], ["Combien je touche après un accident ?", "Je bosse quand ?"]),
        (["demission", "preavis"], ["J'ai droit au chômage ?", "Il me reste combien de congés ?"]),
        (["chomage"], ["Comment je démissionne ?", "Mon contrat finit quand ?"]),
        (["mutuelle", "cpf", "visite", "activite"], ["C'est quoi le CPF ?", "J'ai droit à la prime d'activité ?", "J'ai droit à la mutuelle ?"]),
        (["smic"], ["Je suis au SMIC ?", "Combien je gagne si je bosse 4 h de plus ?"]),
        (["pause"], ["C'est légal de bosser 7 jours de suite ?", "Je finis à quelle heure ?"]),
        (["gagn", "paie", "paye", "salaire"], ["Combien je vais gagner ce mois-ci ?", "Combien je gagne par mois en moyenne ?", "C'est quand la paie ?"]),
        (["demain", "leve", "couch"], ["Je me lève à quelle heure demain ?", "Je me couche à quelle heure ?", "Je pars à quelle heure demain ?"]),
        (["samedi", "dimanche", "week"], ["J'ai quoi ce week-end ?", "Je suis libre dimanche ?", "Combien de week-ends j'ai bossé ?"]),
        (["bosse", "taf", "heures"], ["Combien d'heures il me manque ?", "Combien d'heures sup ce mois-ci ?", "Quel jour je bosse le plus ?"])
    ]

    /// Deux suites au plus, jamais la question qu'on vient de poser.
    static func next(after question: String) -> [String] {
        let words: [String] = DonneesText.words(question)
        let asked: String = words.joined(separator: " ")
        guard let chain = chains.first(where: { DonneesText.hasStem(words, $0.stems) }) else { return [] }
        return Array(chain.next.filter { DonneesText.words($0).joined(separator: " ") != asked }.prefix(2))
    }
}
