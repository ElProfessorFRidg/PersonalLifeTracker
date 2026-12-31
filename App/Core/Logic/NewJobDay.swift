import Foundation

/// La veille, le jour et le soir du tout premier créneau d'un nouveau taf. Pur.
enum NewJobDay: Equatable {
    case eve(at: String, place: String?)
    case today(at: String, minutes: Int, place: String?)
    case done

    /// Un contrat commencé depuis plus longtemps a déjà eu son premier jour, badgé ou non.
    static let startWithinDays: Int = 3

    static func of(_ facts: AppFacts, now: Date, calendar: Calendar) -> NewJobDay? {
        guard facts.running == nil else { return nil }
        let today: Date = calendar.startOfDay(for: now)
        let oldest: Date = calendar.date(byAdding: .day, value: -startWithinDays, to: today) ?? today
        // Un avenant ou un renouvellement au même endroit n'est pas un nouveau taf.
        let fresh: [ContractFact] = facts.contracts.filter { (one: ContractFact) -> Bool in
            calendar.startOfDay(for: one.start) >= oldest && !facts.contracts.contains(where: { $0.id != one.id && $0.start < one.start && isSamePlace($0, one) })
        }
        // Deux missions signées d'avance : la première d'abord.
        guard let soonest = fresh.map({ $0.start }).min(), let contract = fresh.last(where: { $0.start == soonest }) else { return nil }
        let begin: Date = calendar.startOfDay(for: contract.start)
        // Deux tafs en même temps : il faut savoir lequel est où.
        let hasOther: Bool = facts.contracts.contains { (one: ContractFact) -> Bool in
            one.id != contract.id && one.start <= max(now, contract.start) && (one.end.map { $0 >= today } ?? true)
        }
        if hasOther && contract.placeIDs.isEmpty { return nil }
        func isThere(_ start: Date, _ activity: ActivityType, _ place: UUID?) -> Bool {
            if activity != .work || start < begin { return false }
            guard let place = place, !contract.placeIDs.isEmpty else { return !hasOther }
            return contract.placeIDs.contains(place)
        }
        let done: [SessionFact] = facts.sessions.filter { (one: SessionFact) -> Bool in isThere(one.start, one.activity, one.placeID) }
        if let first = done.first {
            let hasMore: Bool = facts.shifts.contains { (one: ShiftFact) -> Bool in one.activity == .work && one.start > now && calendar.isDate(one.start, inSameDayAs: now) }
            guard done.count == 1, !hasMore, let end = first.end, end <= now, calendar.isDate(end, inSameDayAs: now) else { return nil }
            return .done
        }
        let slots: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts.filter { (one: ShiftFact) -> Bool in isThere(one.start, one.activity, one.placeID) }
        // Un créneau passé sans session : le premier jour a sans doute eu lieu.
        guard let next = slots.map({ $0.start }).min(), next > now else { return nil }
        let days: Int = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: next)).day ?? 0
        let at: String = Formatting.clock(next, calendar: calendar)
        // En intérim, l'agence n'est pas là où tu vas.
        let name: String = (contract.kind == .interim ? facts.place(contract.placeIDs.first)?.name : nil) ?? contract.employerName ?? ""
        let place: String? = name.isEmpty || name.count > 18 ? nil : name
        if days == 0 { return .today(at: at, minutes: max(1, Int(next.timeIntervalSince(now)) / 60), place: place) }
        return days == 1 ? .eve(at: at, place: place) : nil
    }

    private static func isSamePlace(_ a: ContractFact, _ b: ContractFact) -> Bool {
        // Même agence, autre mission ailleurs : tout est nouveau.
        if b.kind == .interim, !a.placeIDs.isEmpty, !b.placeIDs.isEmpty, Set(a.placeIDs).isDisjoint(with: b.placeIDs) { return false }
        if let one = a.employerID, let other = b.employerID { return one == other }
        return a.employerName != nil && a.employerName == b.employerName
    }

    var lines: [String] {
        switch self {
        case .eve(let at, let place):
            let there: String = place.map { " chez \($0)" } ?? ""
            return ["Premier jour demain\(there), à \(at).", "Demain, nouveau taf à \(at). Prépare tes affaires ce soir."]
        case .today(let at, let minutes, let place):
            if minutes <= 60 { return ["Premier jour dans \(minutes) min. Respire, ça va le faire.", "Nouveau taf dans \(minutes) min. Va leur montrer."] }
            let there: String = place.map { " chez \($0)" } ?? ""
            return ["Premier jour\(there) à \(at). Ça va aller.", "Nouveau taf à \(at). Arrive dix minutes avant, respire."]
        case .done:
            return ["Premier jour plié. Le plus dur est fait.", "Premier jour dans la poche, bravo.", "Un premier jour, ça crève. Repose-toi bien."]
        }
    }
}
