import Foundation

/// Horaires proposés pour une session passée : le planning du jour, puis ce que tu fais d'habitude à ce lieu. Pur.
enum PastSlots {
    struct Seen: Equatable {
        let start: Date
        let end: Date
        let activity: ActivityType
        let placeID: UUID?
    }

    static let limit: Int = 3

    /// `sessions` : terminées. Rien qui chevauche une session déjà notée, ni qui finit plus tard que maintenant.
    static func propose(day: Date, activity: ActivityType, placeID: UUID?, planned: [ShiftFact], sessions: [Seen], others: [SessionInterval],
                        now: Date, calendar: Calendar) -> [SessionInterval] {
        let weekday: Int = calendar.component(.weekday, from: day)
        let oldest: Date = calendar.date(byAdding: .day, value: -90, to: day) ?? day
        var found: [SessionInterval] = planned
            .filter { calendar.isDate($0.start, inSameDayAs: day) && $0.activity == activity && ($0.placeID == nil || placeID == nil || $0.placeID == placeID) }
            .sorted { $0.start < $1.start }
            .map { SessionInterval(start: $0.start, end: $0.end) }

        // Le même jour de la semaine compte double ; à égalité, le plus récent.
        var habits: [String: (minutes: (Int, Int), score: Int, last: Date)] = [:]
        for session in sessions where session.activity == activity && (placeID == nil || session.placeID == placeID)
            && session.start >= oldest && session.end > session.start && session.end.timeIntervalSince(session.start) < 86_400 {
            let start: Int = quarter(session.start, calendar: calendar)
            let length: Int = Int((session.end.timeIntervalSince(session.start) / 900).rounded()) * 15
            if length < 30 { continue }
            let key: String = "\(start)-\(length)"
            let points: Int = calendar.component(.weekday, from: session.start) == weekday ? 2 : 1
            let old = habits[key]
            habits[key] = ((start, length), (old?.score ?? 0) + points, max(old?.last ?? .distantPast, session.start))
        }
        let ranked = habits.values.sorted { $0.score == $1.score ? $0.last > $1.last : $0.score > $1.score }
        for habit in ranked {
            guard let start = calendar.date(bySettingHour: habit.minutes.0 / 60, minute: habit.minutes.0 % 60, second: 0, of: day) else { continue }
            found.append(SessionInterval(start: start, end: start.addingTimeInterval(Double(habit.minutes.1 * 60))))
        }

        var kept: [SessionInterval] = []
        for slot in found where slot.end <= now && !kept.contains(slot) {
            if others.contains(where: { $0.start < slot.end && $0.end > slot.start }) { continue }
            kept.append(slot)
            if kept.count == limit { break }
        }
        return kept
    }

    /// 17:58 devient 18:00.
    private static func quarter(_ date: Date, calendar: Calendar) -> Int {
        let minutes: Int = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return min(1_425, (minutes + 7) / 15 * 15)
    }
}
