import Foundation

/// La paie du mois a les mêmes dates partout : Paie, Accueil, Outils, Fin de mois, Demande-moi, le relevé envoyé. Pur.
enum PayMonth {
    /// Les jours de clôture par employeur, vides tant que « Période de paie » est désactivée.
    static func closings(isActive: Bool) -> [String: Int] {
        return isActive ? ArgentPeriodData.load().closingDays : [:]
    }

    /// La période en cours pour cet employeur. Sans clôture réglée : du premier au dernier jour du mois.
    static func interval(_ employerKey: String, closings: [String: Int], now: Date, calendar: Calendar) -> DateInterval {
        return ArgentPeriod.interval(containing: now, closingDay: closings[employerKey] ?? 0, calendar: calendar)
    }

    /// « Décembre » veut dire la paie de décembre : un mois du calendrier devient ses vraies dates de paie. Une autre période ne bouge pas.
    static func paid(_ interval: DateInterval, employerKey: String, closings: [String: Int], calendar: Calendar) -> DateInterval {
        guard let day = closings[employerKey], day > 0, FactPeriods.month(interval.start, calendar: calendar) == interval else { return interval }
        return ArgentPeriod.interval(closingMonth: interval.start, closingDay: day, calendar: calendar)
    }
}
