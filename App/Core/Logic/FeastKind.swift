import Foundation

/// L'objet dessiné pour chaque fête : les fériés, et quelques jours qu'on oublie. Pur.
enum FeastKind: String, CaseIterable, Identifiable {
    case newYear, easter, mayDay, cornflower, bridge, kite, fireworks, parasol, chrysanthemum, tree, heart, pumpkin, bouquet

    var id: String { return rawValue }

    /// D'après le nom affiché ; nil pour une fête sans dessin.
    static func named(_ name: String) -> FeastKind? {
        switch name {
        case "Jour de l'an": return .newYear
        case "Lundi de Pâques", "Pâques": return .easter
        case "Fête du Travail": return .mayDay
        // Le bleuet de France se porte ces deux jours-là.
        case "Victoire 1945", "Armistice 1918", "Armistice": return .cornflower
        // Toujours un jeudi : c'est le pont.
        case "Ascension": return .bridge
        case "Lundi de Pentecôte": return .kite
        case "Fête nationale": return .fireworks
        case "Assomption": return .parasol
        case "Toussaint": return .chrysanthemum
        case "Noël", "Réveillon de Noël": return .tree
        case "Saint-Valentin": return .heart
        case "Halloween": return .pumpkin
        case "Fête des mères", "Fête des pères": return .bouquet
        default: return nil
        }
    }

    /// Celle d'aujourd'hui, pour l'Accueil.
    static func today(_ now: Date, calendar: Calendar) -> FeastKind? {
        let day: Date = calendar.startOfDay(for: now)
        let parts: DateComponents = calendar.dateComponents([.year, .month, .day], from: day)
        guard let year = parts.year, let month = parts.month, let number = parts.day else { return nil }
        switch (month, number) {
        case (2, 14): return .heart
        case (10, 31): return .pumpkin
        case (12, 24): return .tree
        default: break
        }
        if day == mothersDay(year, calendar: calendar) || day == fathersDay(year, calendar: calendar) { return .bouquet }
        if day == easter(year, calendar: calendar) { return .easter }
        return BilansStats.holidays(year: year, calendar: calendar).first { calendar.isDate($0.date, inSameDayAs: day) }.flatMap { named($0.name) }
    }

    // MARK: Les dates qui bougent

    static func easter(_ year: Int, calendar: Calendar) -> Date? {
        let found: (month: Int, day: Int) = FrenchHolidays.easter(year: year)
        return calendar.date(from: DateComponents(year: year, month: found.month, day: found.day))
    }

    /// Le dernier dimanche de mai, repoussé au premier de juin quand c'est la Pentecôte.
    static func mothersDay(_ year: Int, calendar: Calendar) -> Date? {
        guard let last = sunday(-1, month: 5, year: year, calendar: calendar) else { return nil }
        let pentecost: Date? = easter(year, calendar: calendar).flatMap { calendar.date(byAdding: .day, value: 49, to: $0) }
        return pentecost == last ? sunday(1, month: 6, year: year, calendar: calendar) : last
    }

    static func fathersDay(_ year: Int, calendar: Calendar) -> Date? { return sunday(3, month: 6, year: year, calendar: calendar) }

    /// Le `rank`-ième dimanche du mois ; -1 pour le dernier.
    private static func sunday(_ rank: Int, month: Int, year: Int, calendar: Calendar) -> Date? {
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)), let length = calendar.range(of: .day, in: .month, for: first)?.count else { return nil }
        let ahead: Int = (8 - calendar.component(.weekday, from: first)) % 7
        let days: [Int] = Array(stride(from: 1 + ahead, through: length, by: 7))
        guard let day = rank < 0 ? days.last : (days.indices.contains(rank - 1) ? days[rank - 1] : nil) else { return nil }
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
    }
}
