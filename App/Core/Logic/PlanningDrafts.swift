import Foundation

/// Un créneau choisi dans l'ajout, pas encore enregistré.
struct PlanningDraft: Equatable, Identifiable {
    var id: UUID = UUID()
    var start: Date
    var end: Date
    var placeID: UUID? = nil
    /// Heures réglées à la main : le jour suivant les reprend.
    var isEdited: Bool = false

    var minutes: Int { return max(0, Int(end.timeIntervalSince(start)) / 60) }
    var interval: DateInterval { return DateInterval(start: start, end: max(start, end)) }
}

/// Toucher un jour suffit : les heures viennent de tes habitudes. Pur.
enum PlanningDrafts {
    /// Tes heures si tu viens de les régler, sinon ton horaire de ce jour-là, sinon celles du jour d'avant, sinon ton horaire le plus fréquent.
    /// Un horaire déjà pris ce jour-là est sauté.
    static func make(on day: Date, drafts: [PlanningDraft], shifts: [ShiftFact], defaultPlace: UUID?, now: Date, calendar: Calendar) -> PlanningDraft {
        let taken: [ShiftFact] = shifts.filter { $0.activity == .work }
        func isFree(_ slot: DateInterval) -> Bool {
            return !taken.contains(where: { $0.start < slot.end && $0.end > slot.start }) && !drafts.contains(where: { $0.start < slot.end && $0.end > slot.start })
        }
        func copy(_ model: PlanningDraft) -> PlanningDraft? {
            let start: Date = PlanningEditRules.at(model.start, on: day, calendar: calendar)
            let slot: DateInterval = DateInterval(start: start, end: PlanningEditRules.end(start: start, time: model.end, calendar: calendar))
            return isFree(slot) ? PlanningDraft(start: slot.start, end: slot.end, placeID: model.placeID, isEdited: model.isEdited) : nil
        }
        if let last = drafts.last, last.isEdited, let same = copy(last) { return same }
        let usual: PlanningDraft? = PlanningHabits.hours(for: day, shifts: shifts, now: now, limit: Int.max, calendar: calendar).lazy
            .compactMap { (h: PlanningHabitHours) -> PlanningDraft? in
                guard let slot = PlanningHabits.interval(h, on: day, calendar: calendar), isFree(slot) else { return nil }
                return PlanningDraft(start: slot.start, end: slot.end, placeID: h.placeID ?? defaultPlace)
            }.first
        if let usual = usual, PlanningHabits.knows(day, shifts: shifts, now: now, calendar: calendar) { return usual }
        if let last = drafts.last, let same = copy(last) { return same }
        if let usual = usual { return usual }
        let slots: [PlanSlot] = shifts.map { PlanSlot(id: $0.id, start: $0.start, end: $0.end, activity: $0.activity) }
        let hours: DateInterval = PlanningEditRules.suggestedHours(day: day, slots: slots, calendar: calendar)
        return PlanningDraft(start: hours.start, end: hours.end, placeID: defaultPlace)
    }

    /// Tes autres horaires, à un toucher : ceux qui passent ce jour-là, sans celui déjà choisi.
    static func others(for draft: PlanningDraft, drafts: [PlanningDraft], shifts: [ShiftFact], now: Date, calendar: Calendar) -> [PlanningHabitHours] {
        return PlanningHabits.hours(for: draft.start, shifts: shifts, now: now, limit: 6, calendar: calendar).filter { (h: PlanningHabitHours) -> Bool in
            guard let slot = PlanningHabits.interval(h, on: draft.start, calendar: calendar), slot != draft.interval else { return false }
            let candidate: PlanningDraft = PlanningDraft(id: draft.id, start: slot.start, end: slot.end)
            return problem(candidate, drafts: drafts, shifts: shifts, calendar: calendar) == nil
        }
    }

    /// Ce qui empêche d'enregistrer : deux tafs au même moment.
    static func problem(_ draft: PlanningDraft, drafts: [PlanningDraft], shifts: [ShiftFact], calendar: Calendar) -> String? {
        if draft.end <= draft.start { return "La fin doit être après le début" }
        if let hit = shifts.first(where: { $0.activity == .work && $0.start < draft.end && $0.end > draft.start }) {
            return "Déjà taf de \(Formatting.clock(hit.start, calendar: calendar)) à \(Formatting.clock(hit.end, calendar: calendar))"
        }
        if let hit = drafts.first(where: { $0.id != draft.id && $0.start < draft.end && $0.end > draft.start }) {
            return "En double avec \(Formatting.clock(hit.start, calendar: calendar)) à \(Formatting.clock(hit.end, calendar: calendar))"
        }
        return nil
    }

    /// Ce qui mérite d'être su sans bloquer : un congé, un cours au même moment.
    static func warning(_ draft: PlanningDraft, lines: [PlanningWeekLine], leaves: [LeaveFact], calendar: Calendar) -> String? {
        let fact: ShiftFact = ShiftFact(start: draft.start, end: draft.end, activity: .work, placeID: draft.placeID)
        if PlanningWeekRules.isOnLeave(fact, leaves: leaves, calendar: calendar) { return "En congé ce jour-là" }
        let lesson: PlanningWeekLine? = lines.first(where: { (l: PlanningWeekLine) -> Bool in
            l.activity == .education && l.state == .plain && l.start < draft.end && (l.end ?? l.start) > draft.start
        })
        guard let hit = lesson, let end = hit.end else { return nil }
        return "Cours de \(Formatting.clock(hit.start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar))"
    }
}
