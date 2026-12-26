import Foundation

/// Relie une session à ce qui était prévu, de la même façon partout. Pur.
enum ShiftChain {
    /// Deux créneaux séparés de moins que ça font une seule présence.
    static let gap: TimeInterval = 10 * 60
    /// En dessous, deux heures qui se touchent ne prouvent rien.
    static let minimumOverlap: TimeInterval = 15 * 60
    /// Avance acceptée pour une session qui tourne encore.
    static let earlyStart: TimeInterval = 2 * 3600

    /// « 10:00 à 14:00 » puis « 14:00 à 18:00 » au même endroit : une journée de 10:00 à 18:00, pas une fin à 14:00.
    static func merged(_ shifts: [ShiftFact]) -> [ShiftFact] {
        var result: [ShiftFact] = []
        for s in shifts.sorted(by: { $0.start < $1.start }) {
            if s.end > s.start, let i = result.indices.suffix(4).last(where: { joins(result[$0], s, within: gap) }) {
                result[i].end = max(result[i].end, s.end)
                result[i].placeID = result[i].placeID ?? s.placeID
                result[i].employerID = result[i].employerID ?? s.employerID
            } else {
                result.append(s)
            }
        }
        return result
    }

    private static func joins(_ a: ShiftFact, _ b: ShiftFact, within pause: TimeInterval) -> Bool {
        let samePlace: Bool = a.placeID == nil || b.placeID == nil || a.placeID == b.placeID
        let sameJob: Bool = a.employerID == nil || b.employerID == nil || a.employerID == b.employerID
        // « Caisse » puis « Rayon », Maths puis Histoire : la même présence. Une révision après un cours, non.
        let sameKind: Bool = a.activity == b.activity && (a.note == EcoleClasses.revisionNote) == (b.note == EcoleClasses.revisionNote)
        return sameKind && samePlace && sameJob && a.end > a.start && b.start <= a.end.addingTimeInterval(pause)
    }

    /// Coupure d'une journée en deux : plus longue, la deuxième partie est un autre passage.
    static let splitBreak: TimeInterval = 90 * 60

    /// « 10:00 à 14:00 » puis « 15:00 à 19:00 » : encore là à 15:00, tu finis à 19:00. Avant, la fin reste 14:00.
    static func reached(_ first: ShiftFact, in shifts: [ShiftFact], by date: Date) -> ShiftFact {
        var slot: ShiftFact = first
        for next in merged(shifts) where next.start > slot.start && next.start < date && joins(slot, next, within: splitBreak) {
            slot.end = max(slot.end, next.end)
        }
        return slot
    }

    /// Le créneau couvert le plus longtemps par cette session. Nil si aucun ne l'est vraiment.
    static func slot(for s: SessionFact, in shifts: [ShiftFact], now: Date) -> ShiftFact? {
        let from: Date = s.start.addingTimeInterval(-86_400)
        let to: Date = end(of: s, now: now).addingTimeInterval(86_400)
        return merged(shifts.filter { $0.end > from && $0.start < to }).filter { covers(s, $0, now: now) }.max { overlap(s, $0, now: now) < overlap(s, $1, now: now) }
    }

    /// Partir deux minutes après le début du créneau suivant ne le fait pas.
    static func covers(_ s: SessionFact, _ shift: ShiftFact, now: Date) -> Bool {
        if s.activity != shift.activity { return false }
        return meets(s.start, end(of: s, now: now), shift.start, shift.end)
    }

    /// Deux moments en commun pour de vrai : un quart d'heure, ou la moitié du plus court.
    static func meets(_ start: Date, _ end: Date, _ otherStart: Date, _ otherEnd: Date) -> Bool {
        let common: TimeInterval = min(end, otherEnd).timeIntervalSince(max(start, otherStart))
        return common > 0 && common >= min(minimumOverlap, otherEnd.timeIntervalSince(otherStart) / 2, end.timeIntervalSince(start) / 2)
    }

    private static func overlap(_ s: SessionFact, _ shift: ShiftFact, now: Date) -> TimeInterval {
        return min(end(of: s, now: now), shift.end).timeIntervalSince(max(s.start, shift.start))
    }

    private static func end(of s: SessionFact, now: Date) -> Date {
        return s.end ?? max(now, s.start.addingTimeInterval(earlyStart))
    }

    /// Fin prévue d'une session commencée à cette heure. Un créneau presque fini laisse la place au suivant.
    /// `now` : une session qui tourne encore dans la deuxième partie de la journée finit avec elle.
    static func plannedEnd(start: Date, activity: ActivityType, shifts: [ShiftFact], now: Date? = nil) -> Date? {
        // Relu à chaque seconde sur l'Accueil : seulement les créneaux autour de la session.
        let around: [ShiftFact] = shifts.filter { $0.end > start.addingTimeInterval(-86_400) && $0.start < start.addingTimeInterval(86_400) }
        let near: [ShiftFact] = merged(around).filter { $0.activity == activity && $0.end > start && $0.start <= start.addingTimeInterval(earlyStart) }
        guard let first = near.first else { return nil }
        let slot: ShiftFact = near.count > 1 && first.end.timeIntervalSince(start) < 20 * 60 ? near[1] : first
        return now.map { reached(slot, in: around, by: $0).end } ?? slot.end
    }
}

extension AppFacts {
    /// Le créneau de taf ou de cours en ce moment, sans session pour lui : tu ne pointes pas, mais t'y es sûrement.
    /// `skipped` : clés de `PlannedWorkDismissals`, « j'y étais pas ».
    func unclocked(at now: Date, skipped: Set<String> = [], calendar: Calendar) -> ShiftFact? {
        if running != nil { return nil }
        return withoutLeaveShifts(calendar: calendar).shifts.last { (shift: ShiftFact) -> Bool in
            if shift.activity != .work && shift.activity != .education { return false }
            if shift.start > now || shift.end <= now { return false }
            if skipped.contains(PlannedWorkDismissals.id(shift: shift.id, start: shift.start, end: shift.end)) { return false }
            return !sessions.contains { ShiftChain.covers($0, shift, now: now) }
        }
    }

    /// Une session en cours, du début de ce créneau. Sans lieu noté : le seul lieu de taf, s'il n'y en a qu'un.
    func clocked(_ shift: ShiftFact) -> AppFacts {
        let work: [PlaceFact] = places.filter { $0.type == .taf }
        let place: UUID? = shift.placeID ?? (shift.activity == .work && work.count == 1 ? work[0].id : nil)
        var known: AppFacts = self
        known.sessions.append(SessionFact(activity: shift.activity, start: shift.start, end: nil, placeID: place))
        return known
    }
}
