import Foundation

/// Des heures que tu fais souvent : début, durée, lieu.
struct PlanningHabitHours: Equatable, Hashable, Identifiable {
    /// Minutes depuis minuit.
    let startMinutes: Int
    let lengthMinutes: Int
    var placeID: UUID? = nil

    var id: String { return "\(startMinutes)-\(lengthMinutes)" }
}

/// Tes horaires habituels, lus dans les créneaux de taf déjà saisis. Pur.
enum PlanningHabits {
    /// Au-delà, un horaire ne dit plus rien de ta vie d'aujourd'hui.
    static let memoryDays: Int = 120

    /// Les heures à proposer pour ces jours, la plus probable d'abord : même jour de semaine, puis la plus fréquente, puis la plus récente.
    static func hours(for days: [Date], shifts: [ShiftFact], now: Date, limit: Int = 4, calendar: Calendar) -> [PlanningHabitHours] {
        let weekdays: Set<Int> = Set(days.map { calendar.component(.weekday, from: $0) })
        var found: [String: (hours: PlanningHabitHours, same: Int, count: Int, last: Date)] = [:]
        for shift in recent(shifts, now: now) {
            guard let hours = hours(of: shift, calendar: calendar) else { continue }
            let isSame: Bool = weekdays.contains(calendar.component(.weekday, from: shift.start))
            var entry: (hours: PlanningHabitHours, same: Int, count: Int, last: Date) = found[hours.id] ?? (hours, 0, 0, shift.start)
            entry.count += 1
            if isSame { entry.same += 1 }
            if shift.start >= entry.last {
                entry.last = shift.start
                entry.hours = hours
            }
            found[hours.id] = entry
        }
        let ranked: [PlanningHabitHours] = found.values.sorted { (a, b) -> Bool in
            if a.same != b.same { return a.same > b.same }
            if a.count != b.count { return a.count > b.count }
            if a.last != b.last { return a.last > b.last }
            return a.hours.startMinutes < b.hours.startMinutes
        }.map { $0.hours }
        return Array(ranked.prefix(limit))
    }

    /// Les prochains créneaux que tu as l'habitude de faire et qui ne sont pas encore au planning.
    /// Il faut deux fois les mêmes heures le même jour de semaine : une seule fois n'est pas une habitude.
    static func upcoming(shifts: [ShiftFact], leaves: [LeaveFact], from: Date, days: Int, now: Date, calendar: Calendar) -> [ShiftFact] {
        var counts: [String: (hours: PlanningHabitHours, weekday: Int, count: Int, last: Date)] = [:]
        for shift in recent(shifts, now: now) {
            guard let hours = hours(of: shift, calendar: calendar) else { continue }
            let weekday: Int = calendar.component(.weekday, from: shift.start)
            let key: String = "\(weekday)-\(hours.id)"
            let known: (hours: PlanningHabitHours, weekday: Int, count: Int, last: Date)? = counts[key]
            counts[key] = (hours, weekday, (known?.count ?? 0) + 1, max(known?.last ?? shift.start, shift.start))
        }
        // Un seul horaire par jour de semaine : le plus fréquent, le plus récent à égalité.
        var best: [Int: (hours: PlanningHabitHours, weekday: Int, count: Int, last: Date)] = [:]
        for entry in counts.values where entry.count >= 2 {
            guard let known = best[entry.weekday] else {
                best[entry.weekday] = entry
                continue
            }
            if (entry.count, entry.last) > (known.count, known.last) { best[entry.weekday] = entry }
        }
        let first: Date = calendar.startOfDay(for: from)
        return (0..<max(0, days)).compactMap { (offset: Int) -> ShiftFact? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: first),
                  let habit = best[calendar.component(.weekday, from: day)]?.hours,
                  let slot = interval(habit, on: day, calendar: calendar), slot.start > now else { return nil }
            // Le jour a déjà du taf : tu sais déjà quand tu bosses.
            let isTaken: Bool = shifts.contains(where: { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) })
                || shifts.contains(where: { $0.start < slot.end && $0.end > slot.start })
            let fact: ShiftFact = ShiftFact(start: slot.start, end: slot.end, activity: .work, placeID: habit.placeID)
            if isTaken || PlanningWeekRules.isOnLeave(fact, leaves: leaves, calendar: calendar) { return nil }
            return fact
        }
    }

    /// Ces heures, ce jour-là. Une nuit finit le lendemain.
    static func interval(_ hours: PlanningHabitHours, on day: Date, calendar: Calendar) -> DateInterval? {
        guard hours.lengthMinutes > 0,
              let start = calendar.date(bySettingHour: hours.startMinutes / 60, minute: hours.startMinutes % 60, second: 0, of: calendar.startOfDay(for: day)),
              let end = calendar.date(byAdding: .minute, value: hours.lengthMinutes, to: start) else { return nil }
        return DateInterval(start: start, end: end)
    }

    private static func recent(_ shifts: [ShiftFact], now: Date) -> [ShiftFact] {
        let oldest: Date = now.addingTimeInterval(-Double(memoryDays) * 86_400)
        return shifts.filter { $0.activity == .work && $0.end > $0.start && $0.start >= oldest }
    }

    private static func hours(of shift: ShiftFact, calendar: Calendar) -> PlanningHabitHours? {
        let parts: DateComponents = calendar.dateComponents([.hour, .minute], from: shift.start)
        let length: Int = Int(shift.end.timeIntervalSince(shift.start)) / 60
        guard length > 0, length <= 24 * 60 else { return nil }
        return PlanningHabitHours(startMinutes: (parts.hour ?? 0) * 60 + (parts.minute ?? 0), lengthMinutes: length, placeID: shift.placeID)
    }
}
