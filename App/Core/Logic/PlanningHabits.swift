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
    /// Semaines A, B, C, D : un rythme plus long ne se lit pas dans quatre mois.
    static let longestCycle: Int = 4
    /// Part des semaines du rythme où le créneau était bien là.
    static let steadyShare: Double = 0.75
    /// Un horaire pas fait depuis plus longtemps a sans doute changé.
    static let staleWeeks: Int = 4

    /// Un horaire, un jour de semaine, et les semaines où il a eu lieu (0 = cette semaine).
    private struct Entry {
        var hours: PlanningHabitHours
        let weekday: Int
        var weeks: [Int] = []
        var last: Date
    }

    /// Les heures à proposer pour ce jour, la plus probable d'abord : ton rythme (semaine A ou B compris), puis le même jour de semaine,
    /// puis la plus fréquente, puis la plus récente.
    static func hours(for day: Date, shifts: [ShiftFact], now: Date, limit: Int = 4, calendar: Calendar) -> [PlanningHabitHours] {
        let list: [Entry] = entries(shifts, now: now, calendar: calendar)
        let weekday: Int = calendar.component(.weekday, from: day)
        let target: Int = week(of: day, now: now, calendar: calendar)
        var found: [String: (hours: PlanningHabitHours, fits: Bool, same: Int, count: Int, last: Date)] = [:]
        for entry in list {
            let isSame: Bool = entry.weekday == weekday
            var item: (hours: PlanningHabitHours, fits: Bool, same: Int, count: Int, last: Date) =
                found[entry.hours.id] ?? (entry.hours, false, 0, 0, entry.last)
            item.count += entry.weeks.count
            if isSame {
                item.same = entry.weeks.count
                item.fits = isExpected(entry, week: target)
            }
            if entry.last >= item.last {
                item.last = entry.last
                item.hours = entry.hours
            }
            found[entry.hours.id] = item
        }
        let ranked: [PlanningHabitHours] = found.values.sorted { (a, b) -> Bool in
            if a.fits != b.fits { return a.fits }
            if a.same != b.same { return a.same > b.same }
            if a.count != b.count { return a.count > b.count }
            if a.last != b.last { return a.last > b.last }
            return a.hours.startMinutes < b.hours.startMinutes
        }.map { $0.hours }
        return Array(ranked.prefix(limit))
    }

    /// Ton horaire le plus fréquent, tous jours confondus, le plus récent à égalité.
    static func usual(shifts: [ShiftFact], now: Date, calendar: Calendar) -> PlanningHabitHours? {
        let byHours: [String: [Entry]] = Dictionary(grouping: entries(shifts, now: now, calendar: calendar), by: { $0.hours.id })
        let ranked: [(hours: PlanningHabitHours, count: Int, last: Date)] = byHours.values.compactMap { (list: [Entry]) in
            guard let latest = list.max(by: { $0.last < $1.last }) else { return nil }
            return (latest.hours, list.reduce(0) { $0 + $1.weeks.count }, latest.last)
        }
        return ranked.max(by: { ($0.count, $0.last) < ($1.count, $1.last) })?.hours
    }

    /// Tes horaires de ce jour de semaine précis, le plus probable d'abord. Vide si tu ne bosses jamais ce jour-là.
    static func ownHours(for day: Date, shifts: [ShiftFact], now: Date, calendar: Calendar) -> [PlanningHabitHours] {
        let weekday: Int = calendar.component(.weekday, from: day)
        let own: Set<String> = Set(entries(shifts, now: now, calendar: calendar).filter { $0.weekday == weekday }.map { $0.hours.id })
        return hours(for: day, shifts: shifts, now: now, limit: 12, calendar: calendar).filter { own.contains($0.id) }
    }

    /// Vrai si tu as déjà travaillé ce jour de semaine : l'horaire proposé est alors le tien, pas celui d'un autre jour.
    static func knows(_ day: Date, shifts: [ShiftFact], now: Date, calendar: Calendar) -> Bool {
        let weekday: Int = calendar.component(.weekday, from: day)
        return entries(shifts, now: now, calendar: calendar).contains(where: { $0.weekday == weekday })
    }

    /// Les prochains créneaux que tu as l'habitude de faire et qui ne sont pas encore au planning.
    /// Il faut un rythme : toutes les semaines, ou une semaine A/B/C/D qui revient. Une seule fois n'est pas une habitude.
    static func upcoming(shifts: [ShiftFact], leaves: [LeaveFact], from: Date, days: Int, now: Date, calendar: Calendar) -> [ShiftFact] {
        let list: [Entry] = entries(shifts, now: now, calendar: calendar)
        let first: Date = calendar.startOfDay(for: from)
        return (0..<max(0, days)).compactMap { (offset: Int) -> ShiftFact? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: first), let habit = expected(on: day, list: list, now: now, calendar: calendar),
                  let slot = interval(habit, on: day, calendar: calendar), slot.start > now else { return nil }
            // Le jour a déjà du taf : tu sais déjà quand tu bosses.
            let isTaken: Bool = shifts.contains(where: { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: day) })
                || shifts.contains(where: { $0.start < slot.end && $0.end > slot.start })
            let fact: ShiftFact = ShiftFact(start: slot.start, end: slot.end, activity: .work, placeID: habit.placeID)
            if isTaken || PlanningWeekRules.isOnLeave(fact, leaves: leaves, calendar: calendar) { return nil }
            return fact
        }
    }

    /// Un seul horaire par jour : le plus fréquent ces six dernières semaines, le plus récent à égalité.
    private static func expected(on day: Date, list: [Entry], now: Date, calendar: Calendar) -> PlanningHabitHours? {
        let weekday: Int = calendar.component(.weekday, from: day)
        let target: Int = week(of: day, now: now, calendar: calendar)
        return list.filter { $0.weekday == weekday && isExpected($0, week: target) }
            .max(by: { (recentCount($0), $0.last) < (recentCount($1), $1.last) })?.hours
    }

    /// Le créneau que tu aurais fait ce jour-là d'après ton rythme, passé ou à venir. Nil si ce n'est pas un jour à toi.
    static func expected(on day: Date, shifts: [ShiftFact], now: Date, calendar: Calendar) -> ShiftFact? {
        guard let habit = expected(on: day, list: entries(shifts, now: now, calendar: calendar), now: now, calendar: calendar),
              let slot = interval(habit, on: day, calendar: calendar) else { return nil }
        return ShiftFact(start: slot.start, end: slot.end, activity: .work, placeID: habit.placeID)
    }

    /// Ces heures, ce jour-là. Une nuit finit le lendemain.
    static func interval(_ hours: PlanningHabitHours, on day: Date, calendar: Calendar) -> DateInterval? {
        guard hours.lengthMinutes > 0,
              let start = calendar.date(bySettingHour: hours.startMinutes / 60, minute: hours.startMinutes % 60, second: 0, of: calendar.startOfDay(for: day)),
              let end = calendar.date(byAdding: .minute, value: hours.lengthMinutes, to: start) else { return nil }
        return DateInterval(start: start, end: end)
    }

    // MARK: Rythme

    /// Le plus court cycle de semaines qui explique ces créneaux, et les semaines du cycle où ils tombent.
    /// « Une sur deux » : 0, 2, 4. « A B B A » : 0, 3, 4, 7. Nil : aucun rythme net.
    static func rhythm(_ weeks: [Int]) -> (length: Int, slots: Set<Int>)? {
        let known: Set<Int> = Set(weeks)
        guard known.count >= 2, let first = known.min(), let last = known.max() else { return nil }
        for length in 1...longestCycle {
            let slots: Set<Int> = Set(known.map { position($0, length) })
            let expected: Int = (first...last).filter { slots.contains(position($0, length)) }.count
            if Double(known.count) >= steadyShare * Double(expected) { return (length, slots) }
        }
        return nil
    }

    private static func position(_ week: Int, _ length: Int) -> Int {
        return ((week % length) + length) % length
    }

    private static func isExpected(_ entry: Entry, week: Int) -> Bool {
        guard let rhythm = rhythm(entry.weeks), let last = entry.weeks.max(), -last <= max(staleWeeks, rhythm.length * 2) else { return false }
        return rhythm.slots.contains(position(week, rhythm.length))
    }

    private static func recentCount(_ entry: Entry) -> Int {
        return entry.weeks.filter { $0 >= -5 }.count
    }

    private static func week(of date: Date, now: Date, calendar: Calendar) -> Int {
        let from: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        let to: Date = PlanningRules.weekStart(for: date, calendar: calendar)
        return Int((Double(calendar.dateComponents([.day], from: from, to: to).day ?? 0) / 7).rounded())
    }

    private static func entries(_ shifts: [ShiftFact], now: Date, calendar: Calendar) -> [Entry] {
        let oldest: Date = now.addingTimeInterval(-Double(memoryDays) * 86_400)
        var found: [String: Entry] = [:]
        for shift in shifts where shift.activity == .work && shift.end > shift.start && shift.start >= oldest {
            guard let hours = hours(of: shift, calendar: calendar) else { continue }
            let weekday: Int = calendar.component(.weekday, from: shift.start)
            let key: String = "\(weekday)-\(hours.id)"
            var entry: Entry = found[key] ?? Entry(hours: hours, weekday: weekday, last: shift.start)
            entry.weeks.append(week(of: shift.start, now: now, calendar: calendar))
            if shift.start >= entry.last {
                entry.last = shift.start
                entry.hours = hours
            }
            found[key] = entry
        }
        return Array(found.values)
    }

    private static func hours(of shift: ShiftFact, calendar: Calendar) -> PlanningHabitHours? {
        let parts: DateComponents = calendar.dateComponents([.hour, .minute], from: shift.start)
        let length: Int = Int(shift.end.timeIntervalSince(shift.start)) / 60
        guard length > 0, length <= 24 * 60 else { return nil }
        return PlanningHabitHours(startMinutes: (parts.hour ?? 0) * 60 + (parts.minute ?? 0), lengthMinutes: length, placeID: shift.placeID)
    }
}
