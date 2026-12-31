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

    /// La dernière fois que tu aurais dû noter : un de tes jours habituels des 7 derniers, resté sans session. Congés exclus.
    static func latest(activity: ActivityType, placeID: UUID?, sessions: [Seen], leaveDays: [DateInterval], others: [SessionInterval],
                       now: Date, calendar: Calendar) -> SessionInterval? {
        for back in 0...6 {
            guard let day = calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: now)) else { continue }
            let weekday: Int = calendar.component(.weekday, from: day)
            if sessions.contains(where: { $0.activity == activity && calendar.isDate($0.start, inSameDayAs: day) }) { continue }
            if leaveDays.contains(where: { $0.start <= day && $0.end > day }) { continue }
            let same: [Seen] = sessions.filter { $0.activity == activity && calendar.component(.weekday, from: $0.start) == weekday }
            // Une seule fois ne fait pas une habitude.
            if same.count < 2 { continue }
            if let slot = propose(day: day, activity: activity, placeID: placeID, planned: [], sessions: same, others: others, now: now, calendar: calendar).first {
                return slot
            }
        }
        return nil
    }

    /// 17:58 devient 18:00.
    private static func quarter(_ date: Date, calendar: Calendar) -> Int {
        let minutes: Int = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return min(1_425, (minutes + 7) / 15 * 15)
    }
}
