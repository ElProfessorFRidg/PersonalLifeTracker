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
            if s.end > s.start, let i = result.lastIndex(where: { joins($0, s) }) {
                result[i].end = max(result[i].end, s.end)
                result[i].placeID = result[i].placeID ?? s.placeID
            } else {
                result.append(s)
            }
        }
        return result
    }

    private static func joins(_ a: ShiftFact, _ b: ShiftFact) -> Bool {
        let samePlace: Bool = a.placeID == nil || b.placeID == nil || a.placeID == b.placeID
        let sameJob: Bool = a.employerID == nil || b.employerID == nil || a.employerID == b.employerID
        return a.activity == b.activity && a.note == b.note && samePlace && sameJob && a.end > a.start && b.start <= a.end.addingTimeInterval(gap)
    }

    /// Le créneau couvert le plus longtemps par cette session. Nil si aucun ne l'est vraiment.
    static func slot(for s: SessionFact, in shifts: [ShiftFact], now: Date) -> ShiftFact? {
        return merged(shifts).filter { covers(s, $0, now: now) }.max { overlap(s, $0, now: now) < overlap(s, $1, now: now) }
    }

    /// Partir deux minutes après le début du créneau suivant ne le fait pas.
    static func covers(_ s: SessionFact, _ shift: ShiftFact, now: Date) -> Bool {
        if s.activity != shift.activity { return false }
        let needed: TimeInterval = min(minimumOverlap, shift.end.timeIntervalSince(shift.start) / 2, end(of: s, now: now).timeIntervalSince(s.start) / 2)
        let common: TimeInterval = overlap(s, shift, now: now)
        return common > 0 && common >= needed
    }

    private static func overlap(_ s: SessionFact, _ shift: ShiftFact, now: Date) -> TimeInterval {
        return min(end(of: s, now: now), shift.end).timeIntervalSince(max(s.start, shift.start))
    }

    private static func end(of s: SessionFact, now: Date) -> Date {
        return s.end ?? max(now, s.start.addingTimeInterval(earlyStart))
    }

    /// Fin prévue d'une session commencée à cette heure. Un créneau presque fini laisse la place au suivant.
    static func plannedEnd(start: Date, activity: ActivityType, shifts: [ShiftFact]) -> Date? {
        let near: [ShiftFact] = merged(shifts).filter { $0.activity == activity && $0.end > start && $0.start <= start.addingTimeInterval(earlyStart) }
        guard let first = near.first else { return nil }
        if near.count > 1, first.end.timeIntervalSince(start) < 20 * 60 { return near[1].end }
        return first.end
    }
}
