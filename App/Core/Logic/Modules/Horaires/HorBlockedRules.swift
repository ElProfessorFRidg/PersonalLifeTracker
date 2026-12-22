import Foundation

/// Une période bloquée (section 114). `weekdays` : 0 = lundi ... 6 = dimanche, vide = tous les jours.
/// Sans heures, la journée entière est bloquée. Une fin avant le début passe minuit.
struct HorBlock: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var startDay: Date
    var endDay: Date
    var startMinute: Int? = nil
    var endMinute: Int? = nil
    var weekdays: [Int] = []
    /// Vrai : « je ne peux pas ». Faux : « je préférerais éviter ».
    var isHard: Bool = true
    var reason: String = ""
}

enum HorBlockedRules {
    static func weekdayIndex(_ date: Date, calendar: Calendar) -> Int {
        return (calendar.component(.weekday, from: date) + 5) % 7
    }

    /// Intervalles réellement bloqués par `block` à l'intérieur de `range`.
    static func intervals(_ block: HorBlock, in range: DateInterval, calendar: Calendar) -> [DateInterval] {
        var result: [DateInterval] = []
        var day: Date = calendar.startOfDay(for: block.startDay)
        let last: Date = calendar.startOfDay(for: block.endDay)
        var guardCount: Int = 0
        while day <= last && day < range.end && guardCount < 800 {
            guardCount += 1
            let next: Date = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
            if block.weekdays.isEmpty || block.weekdays.contains(weekdayIndex(day, calendar: calendar)) {
                var from: Date = day
                var to: Date = next
                if let s = block.startMinute, let e = block.endMinute {
                    from = ScheduleTextParser.date(day: day, minutes: s, calendar: calendar)
                    to = ScheduleTextParser.date(day: day, minutes: e > s ? e : e + 1440, calendar: calendar)
                }
                if from < range.end && to > range.start { result.append(DateInterval(start: from, end: to)) }
            }
            day = next
        }
        return result
    }

    /// Blocages qui touchent [start, end).
    static func blocks(_ blocks: [HorBlock], touching start: Date, end: Date, hardOnly: Bool, calendar: Calendar) -> [HorBlock] {
        guard end > start else { return [] }
        let range: DateInterval = DateInterval(start: start, end: end)
        return blocks.filter { (b: HorBlock) -> Bool in
            if hardOnly && !b.isHard { return false }
            return intervals(b, in: range, calendar: calendar).contains { $0.start < end && $0.end > start }
        }
    }

    /// Créneaux pas encore finis qui tombent dans un blocage.
    static func conflicts(_ list: [HorBlock], shifts: [ShiftFact], now: Date, calendar: Calendar) -> [ShiftFact] {
        return shifts.filter { (s: ShiftFact) -> Bool in
            return s.end > now && !blocks(list, touching: s.start, end: s.end, hardOnly: false, calendar: calendar).isEmpty
        }
    }

    /// Brouillon de message, jamais envoyé tout seul.
    static func draft(for block: HorBlock, calendar: Calendar) -> String {
        let first: String = DonneesText.dayTitle(block.startDay, calendar: calendar)
        var text: String = "Bonjour, je ne suis pas disponible le \(first)"
        if !calendar.isDate(block.startDay, inSameDayAs: block.endDay) {
            text = "Bonjour, je ne suis pas disponible du \(first) au \(DonneesText.dayTitle(block.endDay, calendar: calendar))"
        }
        if let s = block.startMinute, let e = block.endMinute {
            text += " de \(Formatting.clock(minutesFromMidnight: s)) à \(Formatting.clock(minutesFromMidnight: e))"
        }
        let reason: String = block.reason.trimmingCharacters(in: .whitespacesAndNewlines)
        if !reason.isEmpty { text += " (\(reason))" }
        return text + ". Merci !"
    }
}
