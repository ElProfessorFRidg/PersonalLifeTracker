import Foundation

/// « T'as fini ? » : la session tourne encore alors qu'elle devrait être finie.
struct LateEnd: Equatable {
    let date: Date
    /// Fin prévue au planning, nil si rien n'était prévu.
    let end: Date?
}

/// Filet de sécurité quand iOS rate un départ : la question vient toute seule, rien n'est arrêté sans réponse. Pur.
enum LateEndRules {
    /// Laisse passer une prolongation et le temps qu'iOS voie le départ.
    static let delay: TimeInterval = 45 * 60
    /// « Encore là » : redemande plus tard.
    static let repeatDelay: TimeInterval = 2 * 3600
    /// Sans planning, une fin habituelle est moins sûre : plus de marge.
    static let usualDelay: TimeInterval = 90 * 60
    /// Sans fin prévue, même limite que la question de l'Accueil.
    static let unplanned: TimeInterval = 10 * 3600

    /// `usual` : fin habituelle du même jour au même endroit, si le planning ne dit rien.
    /// `stillThere` : dernière fois que tu as répondu « Encore là » pour cette session.
    static func question(start: Date, activity: ActivityType, shifts: [ShiftFact], usual: Date? = nil, stillThere: Date?, now: Date,
                         calendar: Calendar, preferences: NotificationPreferences = .standard) -> LateEnd? {
        let end: Date? = ShiftChain.plannedEnd(start: start, activity: activity, shifts: shifts, now: now)
        let latest: Date = start.addingTimeInterval(unplanned)
        var date: Date = end?.addingTimeInterval(delay) ?? usual.map { min($0.addingTimeInterval(usualDelay), latest) } ?? latest
        if let answer = stillThere { date = max(date, answer.addingTimeInterval(repeatDelay)) }
        date = outsideQuietHours(date, calendar: calendar, preferences: preferences)
        // Heure passée : la question est déjà sur l'Accueil.
        return date > now ? LateEnd(date: date, end: end) : nil
    }

    /// 23:45 en heures silencieuses : la question attend le matin au lieu de disparaître.
    private static func outsideQuietHours(_ date: Date, calendar: Calendar, preferences: NotificationPreferences) -> Date {
        guard DetectionNotificationRules.isQuietHour(date, calendar: calendar, preferences: preferences) else { return date }
        return calendar.nextDate(after: date, matching: DateComponents(hour: preferences.quietEndHour, minute: 5), matchingPolicy: .nextTime) ?? date
    }

    static func title(_ activity: ActivityType) -> String {
        switch activity {
        case .work: return "T'as fini ton taf ?"
        case .education: return "T'as fini tes cours ?"
        case .shopping: return "T'as fini tes courses ?"
        default: return "T'as fini ?"
        }
    }

    static func body(start: Date, end: Date?, calendar: Calendar) -> String {
        if let planned = end { return "Fin prévue à \(Formatting.clock(planned, calendar: calendar)), ça tourne encore." }
        return "Ça tourne depuis \(Formatting.clock(start, calendar: calendar))."
    }
}
