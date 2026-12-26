import Foundation

/// Un rappel tranquille ne tombe ni en plein créneau ni pendant le sommeil d'après une nuit : il attend la sortie, ou passe avant l'embauche. Pur.
enum ReminderMoment {
    static let after: TimeInterval = 15 * 60
    static let before: TimeInterval = 60 * 60
    static let sleep: TimeInterval = 8 * 3600
    /// Plus tard, c'est trop tard pour y penser.
    static let latestHour: Int = 21
    static let earliestHour: Int = 9

    /// Toujours le même jour : le texte dit « demain ». Rien de mieux dans la journée : l'heure d'origine.
    static func free(_ reminders: [ModuleReminder], shifts: [ShiftFact], canBeEarlier: Bool = true, now: Date, calendar: Calendar) -> [ModuleReminder] {
        let busy: [ShiftFact] = ShiftChain.merged(shifts.filter { $0.activity == .work || $0.activity == .education })
        return reminders.map { (one: ModuleReminder) -> ModuleReminder in
            guard !one.isAsked, !one.key.hasSuffix("-soon"), let date = moment(one.date, busy: busy, canBeEarlier: canBeEarlier, now: now, calendar: calendar), date != one.date else { return one }
            return ModuleReminder(key: one.key, date: date, title: one.title, body: one.body, category: one.category, info: one.info)
        }
    }

    static func moment(_ wanted: Date, busy: [ShiftFact], canBeEarlier: Bool, now: Date, calendar: Calendar) -> Date? {
        func block(_ date: Date) -> (start: Date, end: Date)? {
            for one in busy {
                let isNight: Bool = !calendar.isDate(one.start, inSameDayAs: one.end) && one.activity == .work
                let end: Date = one.end.addingTimeInterval(isNight ? sleep : after)
                if one.start <= date, date < end { return (one.start, end) }
            }
            return nil
        }
        guard let first = block(wanted) else { return wanted }
        guard let latest = calendar.date(bySettingHour: latestHour, minute: 0, second: 0, of: wanted),
              let earliest = calendar.date(bySettingHour: earliestHour, minute: 0, second: 0, of: wanted) else { return wanted }
        var date: Date = first.end
        // Deux créneaux de suite : la sortie du dernier.
        while date <= latest, let next = block(date), next.end > date { date = next.end }
        if date <= latest, calendar.isDate(date, inSameDayAs: wanted) { return date }
        let earlier: Date = first.start.addingTimeInterval(-before)
        if canBeEarlier, earlier >= earliest, earlier > now, block(earlier) == nil { return earlier }
        return wanted
    }
}
