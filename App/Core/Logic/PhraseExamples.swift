import Foundation

/// Ce que le champ de recherche comprend, montré dedans : une vraie phrase à la fois, choisie selon ta vie. Pur.
enum PhraseExamples {
    /// Six au plus. Chaque jour commence par une autre.
    static func list(facts: AppFacts, isStudent: Bool, categories: [String], now: Date, calendar: Calendar) -> [String] {
        func day(_ offset: Int) -> String {
            let date: Date = calendar.date(byAdding: .day, value: offset, to: now) ?? now
            return DonneesText.weekdays[calendar.component(.weekday, from: date) - 1]
        }
        var all: [String] = ["2h de sport \(day(2))", "Rappelle-moi de rendre les clés \(day(3))", "Dentiste \(day(4)) 15h", "Lait, pain et œufs", "Paul me doit 15 €", "Spotify 5,99 par mois", "Anniv de Léa \(day(5))", "Resto \(day(6)) soir"]
        if isStudent { all += ["14 en maths", "Focus 25 min", "Maths ex 12 pour \(day(2))"] }
        if let category = categories.first { all.append("\(category) 12,50") }
        // Un créneau à venir : il se corrige aussi d'une phrase.
        let end: Date = calendar.date(byAdding: .day, value: 6, to: calendar.startOfDay(for: now)) ?? now
        if let next = facts.withoutLeaveShifts(calendar: calendar).shifts.filter({ $0.activity == .work && $0.start > now && $0.start < end && !calendar.isDate($0.start, inSameDayAs: now) }).min(by: { $0.start < $1.start }) {
            all.append("Décale \(DonneesText.weekdays[calendar.component(.weekday, from: next.start) - 1]) d'une heure")
        } else {
            all.append("\(DonneesText.capitalized(day(3))) 14h 18h")
        }
        all.append("Combien j'ai bossé ce mois-ci ?")
        let start: Int = (calendar.ordinality(of: .day, in: .year, for: now) ?? 0) * 3 % all.count
        return Array((all[start...] + all[..<start]).prefix(6))
    }
}
