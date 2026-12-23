import Foundation

struct WeekShareDay: Equatable, Identifiable {
    let day: Date
    /// « 14:00 à 18:00 », dans l'ordre.
    let spans: [String]
    let activities: [ActivityType]

    var id: Date { return day }
}

/// Ta semaine à envoyer : une image lisible, ou un fichier agenda. Jamais de montant ni de note. Pur.
enum WeekShareRules {
    static func days(_ shifts: [ShiftFact], weekStart: Date, calendar: Calendar) -> [WeekShareDay] {
        return (0..<7).compactMap { (offset: Int) -> WeekShareDay? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: weekStart),
                  let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            let list: [ShiftFact] = shifts.filter { $0.start >= day && $0.start < next && $0.end > $0.start }.sorted { $0.start < $1.start }
            return WeekShareDay(day: day,
                                spans: list.map { "\(Formatting.clock($0.start, calendar: calendar)) à \(Formatting.clock($0.end, calendar: calendar))" },
                                activities: list.map { $0.activity })
        }
    }

    static func workMinutes(_ shifts: [ShiftFact]) -> Int {
        return shifts.filter { $0.activity == .work }.reduce(0) { $0 + $1.minutes }
    }

    /// Fichier .ics : le même identifiant à chaque envoi, donc un agenda met à jour au lieu de doubler.
    static func ics(_ shifts: [ShiftFact], placeName: (UUID?) -> String?, now: Date) -> String {
        var lines: [String] = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Life Tracker//Planning//FR", "CALSCALE:GREGORIAN"]
        for shift in shifts.sorted(by: { $0.start < $1.start }) where shift.end > shift.start {
            lines += ["BEGIN:VEVENT", "UID:\(shift.id.uuidString)@lifetracker", "DTSTAMP:\(stamp(now))",
                      "DTSTART:\(stamp(shift.start))", "DTEND:\(stamp(shift.end))", "SUMMARY:\(escaped(shift.activity.title))"]
            if let place = placeName(shift.placeID), !place.isEmpty { lines.append("LOCATION:\(escaped(place))") }
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    private static func stamp(_ date: Date) -> String {
        var utc: Calendar = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? utc.timeZone
        let c: DateComponents = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d%02d%02dT%02d%02d%02dZ", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }

    private static func escaped(_ text: String) -> String {
        return text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\n", with: "\\n")
    }
}
