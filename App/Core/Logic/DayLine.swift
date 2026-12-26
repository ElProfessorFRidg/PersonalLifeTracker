import Foundation

/// Une journée en une ligne, pour les notifications : « Taf 11:30 à 15:00 et 18:30 à 23:00 », « Bistrot 18:00 à 23:00 ». Pur.
enum DayLine {
    /// Le nom du lieu, seulement quand t'en as plusieurs au planning : « taf » ne dirait pas lequel.
    static func job(_ shift: ShiftFact, facts: AppFacts) -> String? {
        guard shift.activity == .work, let id = shift.placeID, let place = facts.place(id), !place.name.isEmpty else { return nil }
        let since: Date = shift.start.addingTimeInterval(-28 * 86_400)
        let isShared: Bool = facts.shifts.contains { $0.activity == .work && $0.start > since && $0.placeID != nil && $0.placeID != id }
        return isShared ? place.name : nil
    }

    /// Le même nom deux fois de suite ne se répète pas.
    static func text(_ shifts: [ShiftFact], facts: AppFacts, calendar: Calendar) -> String {
        var parts: [(name: String, hours: [String])] = []
        for shift in ShiftChain.merged(shifts) {
            let name: String = job(shift, facts: facts) ?? AskContext.name(shift)
            let hours: String = "\(Formatting.clock(shift.start, calendar: calendar)) à \(Formatting.clock(shift.end, calendar: calendar))"
            if parts.last?.name == name { parts[parts.count - 1].hours.append(hours) } else { parts.append((name, [hours])) }
        }
        return parts.map { "\($0.name) \(joined($0.hours))" }.joined(separator: ", ")
    }

    private static func joined(_ list: [String]) -> String {
        guard let last = list.last, list.count > 1 else { return list.first ?? "" }
        return list.dropLast().joined(separator: ", ") + " et " + last
    }
}
