import Foundation

/// Un créneau type d'une semaine : jour (0 = lundi), minutes depuis minuit, fin au-delà de 1440 = lendemain.
struct HorSlot: Codable, Equatable, Hashable {
    var day: Int
    var startMinutes: Int
    var endMinutes: Int
    var activity: String = ActivityType.work.rawValue
}

struct HorWeek: Equatable {
    var monday: Date
    var slots: [HorSlot]
}

struct HorPattern: Equatable {
    /// Longueur du cycle en semaines (1 à 4).
    let period: Int
    let matches: Int
    let compared: Int
    var confidence: Double { return compared == 0 ? 0 : Double(matches) / Double(compared) }
    var percent: Int { return Int((confidence * 100).rounded()) }
}

enum HorPatternRules {
    static let minimumConfidence: Double = 0.7
    static let minimumRepeats: Int = 3

    static func slot(for shift: ShiftFact, calendar: Calendar) -> HorSlot {
        let day: Date = calendar.startOfDay(for: shift.start)
        let c: DateComponents = calendar.dateComponents([.hour, .minute], from: shift.start)
        let start: Int = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        return HorSlot(day: HorBlockedRules.weekdayIndex(day, calendar: calendar), startMinutes: start,
                       endMinutes: start + shift.minutes, activity: shift.activity.rawValue)
    }

    /// Semaines consécutives du premier créneau à `before` (exclu), les semaines vides comprises.
    static func weeks(shifts: [ShiftFact], before: Date, calendar: Calendar, limit: Int = 16) -> [HorWeek] {
        let end: Date = PlanningRules.weekStart(for: before, calendar: calendar)
        let past: [ShiftFact] = shifts.filter { $0.start < end && $0.activity == .work }
        guard let first = past.map({ $0.start }).min() else { return [] }
        // Seules les dernières semaines servent : un an d'horaires n'est pas relu pour rien.
        var monday: Date = max(PlanningRules.weekStart(for: first, calendar: calendar),
                               PlanningRules.shiftWeek(end, by: -max(0, limit), calendar: calendar))
        var result: [HorWeek] = []
        while monday < end {
            let next: Date = PlanningRules.shiftWeek(monday, by: 1, calendar: calendar)
            let slots: [HorSlot] = past.filter { $0.start >= monday && $0.start < next }
                .map { slot(for: $0, calendar: calendar) }
                .sorted { ($0.day, $0.startMinutes) < ($1.day, $1.startMinutes) }
            result.append(HorWeek(monday: monday, slots: slots))
            monday = next
        }
        return Array(result.suffix(limit))
    }

    static func similar(_ a: [HorSlot], _ b: [HorSlot], tolerance: Int) -> Bool {
        guard a.count == b.count, !a.isEmpty else { return false }
        return zip(a, b).allSatisfy { (x: HorSlot, y: HorSlot) -> Bool in
            return x.day == y.day && abs(x.startMinutes - y.startMinutes) <= tolerance
                && abs(x.endMinutes - y.endMinutes) <= tolerance
        }
    }

    /// Le plus petit cycle qui colle le mieux, nil s'il n'y a pas assez de répétitions ou de correspondance.
    static func detect(_ weeks: [HorWeek], tolerance: Int = 30) -> HorPattern? {
        var best: HorPattern? = nil
        for period in 1...4 {
            if weeks.count < period * minimumRepeats { continue }
            var matches: Int = 0
            for i in period..<weeks.count where similar(weeks[i].slots, weeks[i - period].slots, tolerance: tolerance) {
                matches += 1
            }
            let found: HorPattern = HorPattern(period: period, matches: matches, compared: weeks.count - period)
            if found.confidence < minimumConfidence { continue }
            if let current = best, current.confidence >= found.confidence { continue }
            best = found
        }
        return best
    }

    /// Créneaux attendus pour la semaine `monday`, en continuant le cycle après l'historique.
    static func suggestion(_ weeks: [HorWeek], pattern: HorPattern, monday: Date, calendar: Calendar) -> [HorSlot] {
        guard let last = weeks.last, weeks.count >= pattern.period else { return [] }
        let days: Int = calendar.dateComponents([.day], from: last.monday, to: monday).day ?? 0
        let ahead: Int = days / 7
        if ahead < 1 { return [] }
        let index: Int = weeks.count - pattern.period + (ahead - 1) % pattern.period
        return weeks[index].slots
    }

    static func explanation(_ p: HorPattern) -> String {
        let what: String = p.period == 1 ? "Tes semaines se ressemblent" : "Ton planning revient toutes les \(p.period) semaines"
        return "\(what) : correspondance \(p.matches) sur \(p.compared)."
    }

    static func describe(_ slot: HorSlot) -> String { return describe([slot]) }

    /// Une ligne par horaire, avec tous ses jours : « Mardi, mercredi et samedi 18:00 à 21:00 ».
    static func describe(_ slots: [HorSlot], separator: String = "\n") -> String {
        let names: [String] = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
        var lines: [(hours: String, days: [String])] = []
        for slot in slots {
            let hours: String = "\(Formatting.clock(minutesFromMidnight: slot.startMinutes)) à \(Formatting.clock(minutesFromMidnight: slot.endMinutes % 1440))"
            let day: String = names[min(max(slot.day, 0), 6)]
            if let i = lines.firstIndex(where: { $0.hours == hours }) { lines[i].days.append(day) } else { lines.append((hours, [day])) }
        }
        return lines.map { (line: (hours: String, days: [String])) -> String in
            let days: String = line.days.count > 1 ? line.days.dropLast().joined(separator: ", ") + " et " + (line.days.last ?? "") : line.days[0]
            return DonneesText.capitalized(days) + " " + line.hours
        }.joined(separator: separator)
    }

    /// Dates d'un créneau type dans la semaine qui commence à `monday`.
    static func interval(_ slot: HorSlot, monday: Date, calendar: Calendar) -> (start: Date, end: Date) {
        let day: Date = calendar.date(byAdding: .day, value: slot.day, to: monday) ?? monday
        return (ScheduleTextParser.date(day: day, minutes: slot.startMinutes, calendar: calendar),
                ScheduleTextParser.date(day: day, minutes: slot.endMinutes, calendar: calendar))
    }
}
