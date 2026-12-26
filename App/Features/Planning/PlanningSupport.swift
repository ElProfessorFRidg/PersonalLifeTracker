import Foundation

/// Aides communes aux écrans Planning : calendrier explicite et conversions modèle vers logique pure.
enum PlanningSupport {

    /// Calendrier grégorien dans le fuseau courant, semaine du lundi (gérée par PlanningRules).
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.current
        c.locale = Locale(identifier: "fr_FR")
        return c
    }

    static func currentWeekStart() -> Date {
        return PlanningRules.weekStart(for: Date(), calendar: calendar)
    }

    static func nextDay(_ date: Date) -> Date {
        return calendar.date(byAdding: .day, value: 1, to: date) ?? date
    }

    /// "lun. 16"
    static func dayShort(_ date: Date) -> String {
        let f: DateFormatter = Formatting.formatter("EEE d", calendar: calendar)
        return f.string(from: date)
    }

    /// Écart fait moins prévu, en phrase.
    static func differenceText(minutes: Int) -> String {
        if minutes == 0 { return "Pile comme prévu" }
        if minutes > 0 { return "\(DonneesText.glued(Formatting.duration(minutes: minutes))) de plus" }
        return "\(DonneesText.glued(Formatting.duration(minutes: -minutes))) de moins"
    }

    /// "08:00 à 12:00"
    static func range(start: Date, end: Date) -> String {
        return "\(Formatting.clock(start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar))"
    }

    static func leaveKindTitle(_ raw: String) -> String {
        switch raw {
        case "paid": return "Congé payé"
        case "unpaid": return "Congé sans solde"
        case "sick": return "Maladie"
        case "accident": return "Accident du taf"
        case "holiday": return "Férié, fermé"
        case "family": return "Absence payée"
        default: return "Congé"
        }
    }
}

extension PlannedShift {
    var planSlot: PlanSlot {
        return PlanSlot(id: uid, start: start, end: end, activity: activity)
    }
}

extension WorkSession {
    var planRealSlot: RealSlot {
        return RealSlot(start: startDate, end: endDate, activity: activity)
    }
}
