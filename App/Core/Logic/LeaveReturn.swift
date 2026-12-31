import Foundation

/// La veille, le jour et le soir de la reprise, après un arrêt ou de vrais congés. Pur.
enum LeaveReturn: Equatable {
    case eve(at: String, wasIll: Bool)
    case today(at: String, minutes: Int, wasIll: Bool)
    case done(wasIll: Bool)

    /// Deux jours posés ne font pas une reprise.
    static let vacationDays: Int = 4
    static let illDays: Int = 3
    /// Plus loin, le retour a déjà eu lieu, badgé ou non.
    static let endedWithinDays: Int = 10

    static func of(_ facts: AppFacts, now: Date, calendar: Calendar) -> LeaveReturn? {
        guard facts.running == nil else { return nil }
        let today: Date = calendar.startOfDay(for: now)
        func day(_ date: Date) -> Date { return calendar.startOfDay(for: date) }
        func gap(_ from: Date, _ to: Date) -> Int { return calendar.dateComponents([.day], from: day(from), to: day(to)).day ?? 0 }
        guard !facts.leaves.contains(where: { day($0.startDay) <= today && day($0.endDay) >= today }),
              let last = facts.leaves.filter({ day($0.endDay) < today }).max(by: { $0.endDay < $1.endDay }), gap(last.endDay, today) <= endedWithinDays,
              last.isIllness || (last.isVacation && !last.isDelicate) else { return nil }
        // Un arrêt prolongé est noté en plusieurs fois.
        var start: Date = last.startDay
        for one in facts.leaves.sorted(by: { $0.startDay > $1.startDay }) where one.isIllness == last.isIllness && one.startDay < start && gap(one.endDay, start) <= 1 { start = one.startDay }
        guard gap(start, last.endDay) + 1 >= (last.isIllness ? illDays : vacationDays) else { return nil }
        let after: Date = calendar.date(byAdding: .day, value: 1, to: day(last.endDay)) ?? today
        let done: [SessionFact] = facts.sessions.filter { $0.activity == .work && $0.start >= after }
        let ahead: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.activity == .work && $0.start >= after }
        if let first = done.first {
            let hasMore: Bool = ahead.contains { $0.start > now && calendar.isDate($0.start, inSameDayAs: now) }
            guard done.allSatisfy({ calendar.isDate($0.start, inSameDayAs: first.start) }), !hasMore, let end = done.last?.end, end <= now, calendar.isDate(end, inSameDayAs: now) else { return nil }
            return .done(wasIll: last.isIllness)
        }
        guard let next = ahead.first?.start, next > now else { return nil }
        let at: String = Formatting.clock(next, calendar: calendar)
        switch gap(now, next) {
        case 0: return .today(at: at, minutes: max(1, Int(next.timeIntervalSince(now)) / 60), wasIll: last.isIllness)
        case 1: return .eve(at: at, wasIll: last.isIllness)
        default: return nil
        }
    }

    var lines: [String] {
        switch self {
        case .eve(let at, let wasIll):
            if wasIll { return ["Reprise demain à \(at). Vas-y doucement.", "Le taf reprend demain, \(at). Ce soir, repos."] }
            return ["Reprise demain à \(at). Profite jusqu'au bout.", "Demain \(at), ça repart. Aujourd'hui compte encore."]
        case .today(let at, let minutes, let wasIll):
            if minutes <= 60 {
                return wasIll ? ["Reprise dans \(minutes) min. À ton rythme.", "Retour au taf dans \(minutes) min. Ménage-toi."]
                    : ["Reprise dans \(minutes) min. Ça revient vite.", "Fin des vacances dans \(minutes) min. Courage."]
            }
            return wasIll ? ["Retour au taf à \(at). Ménage-toi.", "C'est la reprise, à \(at). Rien à prouver."] : ["C'est la reprise, à \(at). Ça revient vite.", "Retour au taf à \(at). Le café aidera."]
        case .done(let wasIll):
            return wasIll ? ["Première journée de retour faite. Repose-toi.", "T'as repris, c'est déjà beaucoup.", "Un jour après l'autre. Celui-là est fait."]
                : ["La reprise, c'est fait. Bien joué.", "Premier jour de retour plié. Le reste suivra.", "T'as repris. Les vacances sont déjà loin ?"]
        }
    }
}
