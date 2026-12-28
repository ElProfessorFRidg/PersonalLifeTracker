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

    /// Vrai si l'un des blocages couvre cet instant.
    static func isBlocked(_ blocks: [HorBlock], at date: Date, calendar: Calendar) -> Bool {
        let instant: DateInterval = DateInterval(start: date, duration: 1)
        return blocks.contains { (block: HorBlock) in
            intervals(block, in: instant, calendar: calendar).contains { $0.start <= date && date < $0.end }
        }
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

    /// Faux quand aucun jour entre les deux dates ne tombe le jour de semaine choisi : le blocage ne bloquerait rien.
    static func blocksSomething(_ block: HorBlock, calendar: Calendar) -> Bool {
        let first: Date = calendar.startOfDay(for: block.startDay)
        let last: Date = calendar.startOfDay(for: block.endDay)
        guard first <= last, let end = calendar.date(byAdding: .day, value: 1, to: last) else { return false }
        let range: DateInterval = DateInterval(start: first, end: end)
        return !intervals(block, in: range, calendar: calendar).isEmpty
    }

    /// Pas encore terminé : le dernier jour n'est pas passé.
    static func isCurrent(_ block: HorBlock, now: Date, calendar: Calendar) -> Bool {
        return calendar.startOfDay(for: block.endDay) >= calendar.startOfDay(for: now)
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

    /// Ce qui prend aussi ton temps à toi : « kiné, mardi 18 h à 20 h ». Une journée bloquée pour le taf reste à toi, et des révisions bloquées sont faites pour réviser.
    static func ownTimes(_ list: [HorBlock], from now: Date, days: Int, calendar: Calendar) -> [ShiftFact] {
        let start: Date = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: days, to: start) else { return [] }
        let range: DateInterval = DateInterval(start: start, end: end)
        return list.filter { $0.isHard && $0.startMinute != nil && $0.endMinute != nil && !DonneesText.hasStem(DonneesText.words($0.reason), ["revis", "exam", "bac", "partiel", "devoir", "etud"]) }
            .flatMap { (block: HorBlock) -> [ShiftFact] in
                intervals(block, in: range, calendar: calendar).map { ShiftFact(start: $0.start, end: $0.end, activity: .personal, note: block.reason.isEmpty ? "Bloqué" : block.reason) }
            }.sorted { $0.start < $1.start }
    }

    /// Un créneau prévu qui tombe dans un blocage : brouillon à envoyer soi-même.
    static func draft(shift: ShiftFact, calendar: Calendar) -> String {
        let day: String = DonneesText.dayTitle(shift.start, calendar: calendar)
        let from: String = Formatting.clock(shift.start, calendar: calendar)
        let to: String = Formatting.clock(shift.end, calendar: calendar)
        return "Bonjour, je ne suis pas disponible pour le créneau du \(day) de \(from) à \(to). Est-ce qu'on peut le déplacer ? Merci !"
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
