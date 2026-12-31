import Foundation

struct ClassWorkConflict: Equatable, Identifiable {
    let shift: ShiftFact
    let classes: [ClassSlot]
    /// Minutes de cours recouvertes par le créneau de travail.
    let missedMinutes: Int
    var id: String { return "\(shift.id.uuidString)-\(Int(shift.start.timeIntervalSince1970))" }
}

/// Règles pures de l'arbitrage cours contre travail (section 115). L'app montre, elle ne tranche jamais.
enum ClassWorkRules {
    static let horizonDays: Int = 28

    static func conflicts(shifts: [ShiftFact], classes: [ClassSlot], now: Date) -> [ClassWorkConflict] {
        let limit: Date = now.addingTimeInterval(Double(horizonDays) * 86_400)
        var result: [ClassWorkConflict] = []
        for shift in shifts where shift.activity == .work && shift.end > now && shift.start < limit {
            let hit: [ClassSlot] = classes.filter { $0.start < shift.end && $0.end > shift.start }
            if hit.isEmpty { continue }
            let overlaps: [StudyBusy] = StudySlotsRules.merged(hit.map { (c: ClassSlot) -> StudyBusy in
                return StudyBusy(start: max(c.start, shift.start), end: min(c.end, shift.end))
            })
            let missed: Int = overlaps.reduce(0) { (sum: Int, b: StudyBusy) -> Int in
                return sum + Int(b.end.timeIntervalSince(b.start)) / 60
            }
            result.append(ClassWorkConflict(shift: shift, classes: hit, missedMinutes: missed))
        }
        return result.sorted { (a: ClassWorkConflict, b: ClassWorkConflict) -> Bool in return a.shift.start < b.shift.start }
    }

    static func draft(dayTitle: String, start: String, end: String) -> String {
        return "Bonjour, j'ai cours pendant le créneau du \(dayTitle) de \(start) à \(end). "
            + "Est-ce qu'on peut le déplacer ou trouver quelqu'un ? Merci."
    }
}
