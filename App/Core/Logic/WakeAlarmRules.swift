import Foundation

struct WakeAlarmSettings: Codable, Equatable {
    /// Temps pour se préparer, avant de partir.
    var prepMinutes: Int = 60
    /// Aucun réveil si la journée commence à cette heure ou après.
    var limitHour: Int = 12
    /// Une deuxième sonnerie 10 min après.
    var ringsTwice: Bool = false
    /// Jours où tu as coupé le réveil, « 2026-12-24 ».
    var skippedDays: [String] = []
}

/// Un réveil prévu, et pourquoi à cette heure.
struct WakeAlarm: Equatable, Identifiable {
    let dayKey: String
    let date: Date
    let first: ShiftFact
    let travelMinutes: Int
    let isOn: Bool

    var id: String { return dayKey }
}

/// Une sonnerie à programmer. L'identifiant ne dépend que du jour : reprogrammer remplace.
struct WakeRing: Equatable {
    let id: UUID
    let date: Date
    let title: String
}

/// Réveil réglé d'après le premier taf ou cours de la journée. Pur.
enum WakeAlarmRules {
    static let days: Int = 7
    static let secondRing: TimeInterval = 10 * 60

    /// `travel` : minutes de trajet jusqu'au créneau, 0 si le lieu n'est pas connu.
    static func alarms(shifts: [ShiftFact], leaves: [LeaveFact], settings: WakeAlarmSettings, now: Date, calendar: Calendar,
                       travel: (ShiftFact) -> Int) -> [WakeAlarm] {
        let today: Date = calendar.startOfDay(for: now)
        return (0..<days).compactMap { (offset: Int) -> WakeAlarm? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            // Un poste de nuit commencé la veille ne fait pas se lever le matin.
            let first: ShiftFact? = shifts
                .filter { $0.start >= day && $0.start < next && $0.end > $0.start && !PlanningWeekRules.isOnLeave($0, leaves: leaves, calendar: calendar) }
                .min(by: { $0.start < $1.start })
            guard let shift = first, calendar.component(.hour, from: shift.start) < settings.limitHour else { return nil }
            if shifts.contains(where: { $0.id != shift.id && $0.start < day && $0.end > day.addingTimeInterval(4 * 3600) }) { return nil }
            let minutes: Int = max(0, travel(shift))
            let date: Date = shift.start.addingTimeInterval(TimeInterval(-(minutes + settings.prepMinutes) * 60))
            if date <= now { return nil }
            let key: String = dayKey(day, calendar: calendar)
            return WakeAlarm(dayKey: key, date: date, first: shift, travelMinutes: minutes, isOn: !settings.skippedDays.contains(key))
        }
    }

    static func rings(_ alarms: [WakeAlarm], ringsTwice: Bool, calendar: Calendar) -> [WakeRing] {
        return alarms.filter { $0.isOn }.flatMap { (a: WakeAlarm) -> [WakeRing] in
            let title: String = reason(a, calendar: calendar)
            let first: WakeRing = WakeRing(id: ringID(a.dayKey, 0), date: a.date, title: title)
            return ringsTwice ? [first, WakeRing(id: ringID(a.dayKey, 1), date: a.date.addingTimeInterval(secondRing), title: title)] : [first]
        }
    }

    /// « Taf à 09:00 »
    static func reason(_ alarm: WakeAlarm, calendar: Calendar) -> String {
        return "\(alarm.first.activity.title) à \(Formatting.clock(alarm.first.start, calendar: calendar))"
    }

    /// Coupe ou remet un jour. Les jours passés sont oubliés.
    static func toggled(_ key: String, on: Bool, settings: WakeAlarmSettings, now: Date, calendar: Calendar) -> WakeAlarmSettings {
        var result: WakeAlarmSettings = settings
        let today: String = dayKey(now, calendar: calendar)
        result.skippedDays = settings.skippedDays.filter { $0 >= today && $0 != key }
        if !on { result.skippedDays.append(key) }
        return result
    }

    static func dayKey(_ day: Date, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static func ringID(_ key: String, _ index: UInt8) -> UUID {
        let d: [UInt8] = Array(key.utf8) + Array(repeating: 0, count: 10)
        return UUID(uuid: (0xAE, 0x11, d[0], d[1], d[2], d[3], d[5], d[6], d[8], d[9], 0, 0, 0, 0, 0, index))
    }
}
