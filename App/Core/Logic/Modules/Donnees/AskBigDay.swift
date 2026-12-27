import Foundation

/// « Le concert c'est quand ? », « combien de jours avant le permis ? »
struct AskBigDay {
    let words: [String]
    let days: [BigDay]
    let facts: AppFacts
    let now: Date
    let calendar: Calendar

    func answer() -> AskAnswer? {
        guard DonneesText.hasStem(words, ["quand", "jour", "date"]) else { return nil }
        // Le nom entier d'abord : « Concert de Zaho » et « Concert de Jul » ne se mélangent pas.
        let ranked: [(day: BigDay, hits: Int)] = BigDays.ordered(BigDaysData(days: days), now: now, calendar: calendar)
            .map { (day: BigDay) in (day, DonneesText.words(day.name).filter { $0.count >= 3 && words.contains($0) }.count) }
        guard let best = ranked.map({ $0.hits }).max(), best > 0, let day = ranked.first(where: { $0.hits == best })?.day else { return nil }
        let left: Int = BigDays.daysLeft(day, now: now, calendar: calendar)
        var text: String = "\(day.name) : \(DonneesText.day(day.date, calendar: calendar)), \(BigDays.when(left).lowercased())."
        let info: BigDays.Before = BigDays.before(day, facts: facts, now: now, calendar: calendar)
        if let clash = info.clash {
            text += " \(BigDays.clashText(clash)), \(BigDays.hours(clash, calendar: calendar))."
        } else if left > 1 && info.minutes > 0 {
            text += " \(ContractHoursText.hours(info.minutes)) de taf d'ici là."
        }
        return AskAnswer(text: text, basis: nil, understood: true)
    }

    private static let counted: [String] = ["taf", "boss", "boulot", "travail", "bosse", "paie", "paye", "salaire", "vacance", "conge", "repos", "off", "week", "contrat", "cdd", "essai", "fini", "repren", "reprise", "libre", "ferie", "noel", "paque", "rentree",
                                            "creneau", "recap", "bac", "brevet", "exam", "partiel", "oral", "epreuve", "controle", "philo", "cours", "ds", "cap", "bts", "reste", "mois", "semaine", "annee", "ete", "hiver", "printemps", "automne", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche", "demain"]

    /// Une date qu'on demande et que personne n'a notée. Un anniversaire se demande aussi avec « quand ».
    static func missing(_ words: [String]) -> AskAnswer? {
        let text: String = " " + words.joined(separator: " ") + " "
        let isCount: Bool = text.contains(" dans combien de jours ") || text.contains(" dans combien de temps ")
        let isBirthday: Bool = DonneesText.hasStem(words, ["anniv"]) && !words.contains("mon")
        guard isCount || isBirthday && (words.contains("quand") || words.contains("combien") || words.contains("date")), isBirthday || !DonneesText.hasStem(words, counted) else { return nil }
        let rest: [String] = words.filter { !["dans", "combien", "de", "jours", "temps", "c", "est", "le", "la", "l", "les", "mon", "ma", "mes", "y", "a", "du", "des"].contains($0) }
        guard let name = rest.first, rest.count <= 4, DonneesText.months.allSatisfy({ DonneesText.fold($0) != name }), Int(name) == nil else { return nil }
        let example: String = isBirthday ? "anniversaire de Léa le 3 mars" : "concert le 3 mars"
        return AskAnswer(text: "Pas noté. Dis « \(example) », je compte les jours.", basis: nil, understood: true, moduleID: "big_day")
    }
}
