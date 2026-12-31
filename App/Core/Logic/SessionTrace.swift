import Foundation

/// Une session finie posée sur son créneau : ce qui a débordé, ce qui a manqué, les pauses. En fractions de la largeur. Pur.
struct SessionTrace: Equatable {
    let planned: ClosedRange<Double>
    let done: ClosedRange<Double>
    let pauses: [ClosedRange<Double>]
    let startText: String
    let endText: String

    /// Nil sans créneau du même type qui touche la session.
    static func make(start: Date, end: Date, activity: ActivityType, pauses: [BreakInterval], shifts: [ShiftFact]) -> SessionTrace? {
        guard end > start else { return nil }
        func shared(_ shift: ShiftFact) -> TimeInterval { return min(shift.end, end).timeIntervalSince(max(shift.start, start)) }
        guard let slot = shifts.filter({ $0.activity == activity && $0.end > $0.start && shared($0) > 0 }).max(by: { shared($0) < shared($1) }) else { return nil }
        let first: Date = min(start, slot.start)
        let length: TimeInterval = max(end, slot.end).timeIntervalSince(first)
        func place(_ from: Date, _ to: Date) -> ClosedRange<Double> {
            let low: Double = from.timeIntervalSince(first) / length
            return low...max(low, to.timeIntervalSince(first) / length)
        }
        let breaks: [ClosedRange<Double>] = pauses.compactMap { (pause: BreakInterval) -> ClosedRange<Double>? in
            let from: Date = max(pause.start, start)
            let to: Date = min(pause.end ?? end, end)
            return to > from ? place(from, to) : nil
        }
        return SessionTrace(planned: place(slot.start, slot.end), done: place(start, end), pauses: breaks,
                            startText: text(from: slot.start, to: start, early: "en avance", late: "de retard"),
                            endText: text(from: slot.end, to: end, early: "avant la fin", late: "de plus"))
    }

    /// Les minutes affichées ailleurs, sans les secondes.
    private static func text(from planned: Date, to real: Date, early: String, late: String) -> String {
        let minutes: Int = Int((planned.timeIntervalSinceReferenceDate / 60).rounded(.down)) - Int((real.timeIntervalSinceReferenceDate / 60).rounded(.down))
        if minutes == 0 { return "Pile à l'heure" }
        return "\(Formatting.duration(minutes: abs(minutes))) \(minutes > 0 ? early : late)"
    }
}
