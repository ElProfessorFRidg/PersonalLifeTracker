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
        if weekday == 1 || weekday >= 5 { first.append("Mon planning de la semaine prochaine") }
        // « Je finis à quelle heure ? » ne sert à rien chez toi.
        let rest: [String] = AskRules.suggestions.filter { !first.contains($0) && (isWorking || $0 != "Je finis à quelle heure ?") }
        return Array((first + rest).prefix(limit))
    }
}
