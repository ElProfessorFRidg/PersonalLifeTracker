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
    /// Jours dont la case n'a pas pu être lue : ni là, ni en repos. Nil dans les anciens fichiers.
    var unread: [Date]? = nil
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
        result[index].unread?.removeAll { $0 >= monday && $0 < end }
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

    /// Personnes sur le planning dont l'horaire de ce jour n'a pas pu être lu.
    static func unread(_ team: [EchMember], on day: Date, calendar: Calendar) -> [String] {
        return team.filter { (m: EchMember) -> Bool in
            (m.unread ?? []).contains { calendar.isDate($0, inSameDayAs: day) } && !m.slots.contains { calendar.isDate($0.start, inSameDayAs: day) }
        }.map { $0.name }
    }
}

/// Une journée de l'équipe : chacun sur sa ligne, toi compris. Pur.
struct TeamDay: Equatable {
    struct Row: Equatable, Identifiable {
        let name: String
        let isMe: Bool
        let slots: [EchTeamSlot]
        var id: String { return isMe ? "moi" : name }
        var start: Date { return slots.map { $0.start }.min() ?? .distantFuture }
    }

    let day: Date
    let rows: [Row]
    /// L'axe, à l'heure pleine.
    let from: Date
    let to: Date

    var hasMates: Bool { return rows.contains { !$0.isMe } }

    func share(_ date: Date) -> Double {
        let length: Double = to.timeIntervalSince(from)
        return length <= 0 ? 0 : min(1, max(0, date.timeIntervalSince(from) / length))
    }

    /// Vrai si tes heures croisent celles de cette personne, même un moment.
    func isWithYou(_ row: Row) -> Bool {
        guard !row.isMe, let me = rows.first(where: { $0.isMe }) else { return false }
        return row.slots.contains { (slot: EchTeamSlot) -> Bool in me.slots.contains { slot.start < $0.end && $0.start < slot.end } }
    }

    /// Toi et ceux qui croisent tes heures. Un jour sans toi, ou sans personne avec toi : tout le monde.
    var together: [Row] {
        let near: [Row] = rows.filter { $0.isMe || isWithYou($0) }
        return near.contains { !$0.isMe } ? near : rows
    }

    init?(team: [EchMember], mine: [ShiftFact], on day: Date, calendar: Calendar) {
        let me: [EchTeamSlot] = mine.filter { calendar.isDate($0.start, inSameDayAs: day) }.map { EchTeamSlot(start: $0.start, end: $0.end) }
        var all: [Row] = team.map { (m: EchMember) -> Row in
            Row(name: m.name, isMe: false, slots: m.slots.filter { calendar.isDate($0.start, inSameDayAs: day) }.sorted { $0.start < $1.start })
        }
        if !me.isEmpty { all.append(Row(name: "Toi", isMe: true, slots: me.sorted { $0.start < $1.start })) }
        let kept: [Row] = all.filter { !$0.slots.isEmpty }.sorted { $0.start != $1.start ? $0.start < $1.start : ($0.isMe ? "" : $0.name) < ($1.isMe ? "" : $1.name) }
        guard let first = kept.flatMap({ $0.slots }).map({ $0.start }).min(), let last = kept.flatMap({ $0.slots }).map({ $0.end }).max() else { return nil }
        self.day = calendar.startOfDay(for: day)
        rows = kept
        from = calendar.dateInterval(of: .hour, for: first)?.start ?? first
        let hour: DateInterval? = calendar.dateInterval(of: .hour, for: last)
        to = hour.map { $0.start == last ? last : $0.end } ?? last
    }

    /// Les jours qui valent un tableau : au moins un collègue. Le premier où tu bosses d'abord dans l'écran.
    static func days(team: [EchMember], from now: Date, limit: Int = 7, calendar: Calendar) -> [Date] {
        let today: Date = calendar.startOfDay(for: now)
        let all: Set<Date> = Set(team.flatMap { $0.slots }.filter { $0.end > now }.map { calendar.startOfDay(for: $0.start) })
        return Array(all.filter { $0 >= today }.sorted().prefix(limit))
    }

    /// Autour de ton arrivée ou de ta fin, une relève à moins de tant de minutes près compte.
    static let relayMinutes: Double = 30

    /// Qui est déjà là quand tu arrives, et qui prend ta suite.
    /// `isSure` faux : il manque l'horaire de quelqu'un, l'app ne dit pas que tu fermes.
    func relay(isSure: Bool = true, calendar: Calendar) -> [String] {
        guard let me = rows.first(where: { $0.isMe }), let start = me.slots.first?.start, let end = me.slots.last?.end else { return [] }
        let mates: [Row] = rows.filter { !$0.isMe }
        let there: [String] = mates.filter { $0.slots.contains { $0.start < start && $0.end > start } }.map { $0.name }
        let next: [(name: String, at: Date)] = mates.flatMap { (row: Row) -> [(name: String, at: Date)] in
            row.slots.filter { abs($0.start.timeIntervalSince(end)) <= TeamDay.relayMinutes * 60 }.map { (row.name, $0.start) }
        }
        let closing: [String] = mates.filter { $0.slots.contains { $0.start < end && $0.end > end } }.map { $0.name }
        var lines: [String] = []
        if !there.isEmpty { lines.append("Déjà là quand tu arrives : \(there.joined(separator: ", "))") }
        if let relay = next.min(by: { $0.at < $1.at }) {
            lines.append("\(relay.name) prend la suite à \(Formatting.clock(relay.at, calendar: calendar))")
        } else if !closing.isEmpty {
            lines.append("Encore là quand tu pars : \(closing.joined(separator: ", "))")
        } else if mates.count >= 2 && isSure {
            // Une seule personne connue ne dit rien des autres.
            lines.append("Tu fermes")
        }
        return lines
    }
}
