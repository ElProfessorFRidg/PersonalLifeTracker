import Foundation

struct EchTeamSlot: Codable, Equatable {
    var start: Date
    var end: Date
}

struct EchMember: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var slots: [EchTeamSlot] = []
    /// Lundis des semaines dont on a lu le planning de cette personne.
    var weeks: [Date] = []
}

enum EchTeamRules {
    /// Ajoute ou remplace la semaine `monday` d'une personne (même prénom sans tenir compte des majuscules).
    static func merging(_ team: [EchMember], name: String, monday: Date, slots: [EchTeamSlot], calendar: Calendar) -> [EchMember] {
        let clean: String = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return team }
        var result: [EchMember] = team
        let index: Int = result.firstIndex { $0.name.caseInsensitiveCompare(clean) == .orderedSame } ?? result.count
        if index == result.count { result.append(EchMember(name: clean)) }
        let end: Date = PlanningRules.shiftWeek(monday, by: 1, calendar: calendar)
        result[index].slots.removeAll { $0.start >= monday && $0.start < end }
        result[index].slots += slots
        if !result[index].weeks.contains(monday) { result[index].weeks.append(monday) }
        return result
    }

    /// Les prochains créneaux connus d'une personne.
    static func upcoming(_ member: EchMember, after now: Date, limit: Int = 3) -> [EchTeamSlot] {
        return Array(member.slots.filter { $0.end > now }.sorted { $0.start < $1.start }.prefix(limit))
    }

    static func present(_ team: [EchMember], start: Date, end: Date) -> [String] {
        return team.filter { m in m.slots.contains { $0.start < end && start < $0.end } }.map { $0.name }
    }

    /// « Avec Karim, Zoé et 2 autres », nil si personne n'est connu.
    static func company(_ team: [EchMember], start: Date, end: Date) -> String? {
        let names: [String] = present(team, start: start, end: end)
        if names.isEmpty { return nil }
        if names.count <= 3 { return "Avec " + names.joined(separator: ", ") }
        return "Avec \(names[0]), \(names[1]) et \(names.count - 2) autres"
    }

    /// Personnes dont on connaît la semaine et qui n'ont rien ce jour-là d'après le planning.
    static func free(_ team: [EchMember], on day: Date, calendar: Calendar) -> [String] {
        let monday: Date = PlanningRules.weekStart(for: day, calendar: calendar)
        return team.filter { (m: EchMember) -> Bool in
            return m.weeks.contains(monday) && !m.slots.contains { calendar.isDate($0.start, inSameDayAs: day) }
        }.map { $0.name }
    }
}
