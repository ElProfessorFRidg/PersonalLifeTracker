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

    // MARK: Pas comprise

    /// Un exemple par sujet, tous compris par l'app : de quoi rattraper une question mal écrite.
    static let known: [String] = AskRules.suggestions + chains.flatMap { $0.next } + [
        "Combien d'heures de cours cette semaine ?", "Combien de dimanches j'ai bossé ?", "Combien de nuits j'ai fait ?", "C'est quand mon prochain jour de repos ?", "Il me reste combien de congés ?",
        "C'est quand le prochain jour férié ?", "Combien il me reste jusqu'à la paie ?", "Combien coûtent mes abonnements ?", "Qui me doit de l'argent ?", "C'est quoi mes devoirs ?",
        "C'est quoi ma moyenne ?", "C'est quand mon examen ?", "Mes prochains rendez-vous ?", "J'ai quoi à faire ?", "C'est quand mon prochain cours ?", "Mon contrat finit quand ?",
        "C'est quoi mon taux horaire ?", "Mes résolutions", "Mes trophées", "Où je vois ma fiche de paie ?", "Combien de jours avant les vacances ?", "Combien j'ai dépensé ce mois-ci ?"
    ]

    private static let small: Set<String> = ["est", "que", "quoi", "quel", "quelle", "quand", "combien", "les", "des", "mes", "mon", "une", "pour", "avec", "dans", "sur", "est", "ce", "cette", "suis", "fait", "faire", "ai", "me", "moi"]

    /// Les trois questions connues qui ressemblent le plus, même mal tapée. Rien si aucune ne partage un vrai mot.
    static func closest(to question: String, limit: Int = 3) -> [String] {
        let said: [Set<String>] = DonneesText.words(question).filter { $0.count >= 3 && !small.contains($0) }.map(pairs)
        if said.isEmpty { return [] }
        var seen: Set<String> = []
        let scored: [(text: String, score: Double, rank: Int)] = known.enumerated().compactMap { (index: Int, one: String) -> (text: String, score: Double, rank: Int)? in
            guard seen.insert(one).inserted else { return nil }
            let own: [Set<String>] = DonneesText.words(one).filter { $0.count >= 3 && !small.contains($0) }.map(pairs)
            let score: Double = said.reduce(0) { (sum: Double, word: Set<String>) -> Double in
                let best: Double = own.map { alike(word, $0) }.max() ?? 0
                return best >= 0.5 ? sum + best : sum
            }
            // À égalité, la plus courte : elle ne parle que de ça.
            return score > 0 ? (one, score, own.count * 1000 + index) : nil
        }
        return Array(scored.sorted { $0.score == $1.score ? $0.rank < $1.rank : $0.score > $1.score }.prefix(limit).map { $0.text })
    }

    /// Les lettres deux par deux, avec le début du mot : « moyene » et « moyenne » en partagent presque toutes.
    private static func pairs(_ word: String) -> Set<String> {
        let letters: [Character] = [" "] + Array(word)
        return Set(zip(letters, letters.dropFirst()).map { "\($0)\($1)" })
    }

    private static func alike(_ a: Set<String>, _ b: Set<String>) -> Double {
        return a.isEmpty || b.isEmpty ? 0 : 2 * Double(a.intersection(b).count) / Double(a.count + b.count)
    }

    /// Deux suites au plus, jamais la question qu'on vient de poser.
    static func next(after question: String) -> [String] {
        let words: [String] = DonneesText.words(question)
        let asked: String = words.joined(separator: " ")
        guard let chain = chains.first(where: { DonneesText.hasStem(words, $0.stems) }) else { return [] }
        return Array(chain.next.filter { DonneesText.words($0).joined(separator: " ") != asked }.prefix(2))
    }
}
