import Foundation

/// Créneau prévu à vérifier : « Prévu à 10:00, je ne te vois pas. »
struct MissedShift: Equatable {
    let shift: ShiftFact
    let date: Date
}

/// Filet de sécurité quand rien n'a démarré alors qu'un créneau a commencé. Pur : ne crée jamais de session.
enum MissedShiftRules {
    /// Laisse passer un petit retard et le temps qu'iOS voie l'arrivée.
    static let delay: TimeInterval = 20 * 60
    /// Une session en cours depuis moins de 12 h couvre les créneaux suivants : la suite se vérifie après son arrêt.
    static let runningCover: TimeInterval = 12 * 3600

    /// `tracksClasses` : faux sans lieu de cours, sinon chaque cours poserait la question.
    static func pending(shifts: [ShiftFact], sessions: [SessionFact], leaves: [LeaveFact], tracksClasses: Bool,
                        now: Date, calendar: Calendar) -> [MissedShift] {
        let horizon: Date = now.addingTimeInterval(7 * 24 * 3600)
        let sorted: [ShiftFact] = shifts.sorted { $0.start < $1.start }
        var result: [MissedShift] = []
        for shift in sorted {
            let date: Date = shift.start.addingTimeInterval(delay)
            guard date > now, date < min(shift.end, horizon) else { continue }
            guard shift.activity == .work || (shift.activity == .education && tracksClasses) else { continue }
            if PlanningWeekRules.isOnLeave(shift, leaves: leaves, calendar: calendar) { continue }
            if follows(shift, in: sorted, calendar: calendar) { continue }
            if sessions.contains(where: { covers($0, shift: shift, now: now) }) { continue }
            result.append(MissedShift(shift: shift, date: date))
        }
        return result
    }

    /// Suite d'un autre créneau de la même activité : une seule question. Les cours d'une journée n'en posent qu'une.
    private static func follows(_ shift: ShiftFact, in all: [ShiftFact], calendar: Calendar) -> Bool {
        return all.contains { (other: ShiftFact) -> Bool in
            if other.id == shift.id || other.activity != shift.activity || other.start >= shift.start { return false }
            if shift.activity == .education { return calendar.isDate(other.start, inSameDayAs: shift.start) }
            return shift.start.timeIntervalSince(other.end) <= 15 * 60
        }
    }

    private static func covers(_ session: SessionFact, shift: ShiftFact, now: Date) -> Bool {
        // En cours pendant que le taf commence : tu n'es pas au taf, la question reste utile.
        if session.activity != shift.activity { return false }
        guard let end = session.end else {
            return shift.start < session.start.addingTimeInterval(runningCover)
        }
        return session.start < shift.end && end > shift.start
    }

    static func title(_ activity: ActivityType) -> String {
        return activity == .education ? "Tes cours ont commencé" : "Ton taf a commencé"
    }

    /// `job` : son nom, quand t'en as deux.
    static func body(_ shift: ShiftFact, job: String? = nil, calendar: Calendar) -> String {
        return "\(job.map { "\($0), prévu" } ?? "Prévu") à \(Formatting.clock(shift.start, calendar: calendar)), je ne te vois pas. Tu y es ?"
    }
}
