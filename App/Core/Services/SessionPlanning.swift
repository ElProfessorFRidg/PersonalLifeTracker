import Foundation
import SwiftData

extension WorkSession {
    /// Le créneau du planning ou de l'emploi du temps qui correspond à cette session, nil si aucun. Avec deux tafs, jamais
    /// le créneau de l'autre. `leaving` : heure où on t'a vu parti, si la session n'est pas encore fermée.
    @MainActor
    func plannedSlot(in context: ModelContext, leaving: Date? = nil) -> ShiftFact? {
        if activity == .education {
            return ClassDayRules.slot(arrival: startDate, leaving: leaving ?? endDate, placeID: place?.uid,
                                      classes: ClassDayReader.classes(on: startDate, context: context, calendar: calendar), calendar: calendar)
        }
        let from: Date = startDate.addingTimeInterval(-24 * 3600)
        // Assez loin pour voir la suite de la journée : deux créneaux d'affilée n'en font qu'un.
        let to: Date = startDate.addingTimeInterval(16 * 3600)
        let query = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.start > from && $0.start <= to })
        let found: [PlannedShift] = (try? context.fetch(query)) ?? []
        if found.isEmpty { return nil }
        let own: Set<UUID>? = activity == .work ? place.map { SchedulePlaceSessions.shiftIDs(at: $0, context: context, now: startDate) } : nil
        // Un jour de congé, ou un « Pas venu » déjà dit : ce créneau ne confirme rien.
        let refused: Set<String> = Set(PlannedWorkDismissals.decode(UserDefaults.standard.data(forKey: PlannedWorkDismissals.key) ?? Data()).keys)
        let leaves: [LeaveFact] = ((try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? []).map { (l: LeaveEntry) -> LeaveFact in
            LeaveFact(id: l.uid, startDay: l.startDay, endDay: l.endDay, kind: l.kindRaw, employerID: l.employerUID, note: l.note)
        }
        let kept: [PlannedShift] = found.filter { (s: PlannedShift) -> Bool in
            if refused.contains(PlannedWorkDismissals.id(shift: s.uid, start: s.start, end: s.end)) { return false }
            let fact: ShiftFact = ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: s.placeUID, employerID: s.employerUID)
            return !PlanningWeekRules.isOnLeave(fact, leaves: leaves, calendar: calendar)
        }
        let shifts: [ShiftFact] = kept.filter { own?.contains($0.uid) ?? true }.map { (s: PlannedShift) -> ShiftFact in
            ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: own == nil ? s.placeUID : nil)
        }
        return DetectionPlanning.slot(arrival: startDate, activity: activity, placeID: place?.uid, shifts: shifts, leaving: leaving ?? endDate)
    }

    /// Les heures détectées restent telles quelles. Le planning tranche seulement une heure en zone de doute.
    func confirm(asPlanned slot: ShiftFact, base: CalculationBase) {
        if chosenStart == nil {
            chosenStart = DetectionPlanning.chosenBound(startDate, planned: slot.start, base: base, calendar: calendar)
        }
        if let end = endDate, chosenEnd == nil {
            chosenEnd = DetectionPlanning.chosenBound(end, planned: slot.end, base: base, calendar: calendar)
        }
        isConfirmed = true
    }
}

extension PlannedConfirmation {
    /// Planning arrivé après coup : les sessions détectées qui le suivent sont confirmées. Renvoie leur nombre.
    @MainActor
    func confirmPast(in context: ModelContext, base: CalculationBase, now: Date = Date()) -> Int {
        guard isEnabled else { return 0 }
        let from: Date = now.addingTimeInterval(-31 * 24 * 3600)
        let gps: String = SessionSource.gps.rawValue
        let query = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> {
            !$0.isConfirmed && $0.startDate > from && $0.sourceRaw == gps
        })
        let guessed: Set<String> = Set(guessedIDs)
        var count: Int = 0
        let waiting: [WorkSession] = (try? context.fetch(query)) ?? []
        for group in Dictionary(grouping: waiting.filter { !guessed.contains($0.uid.uuidString) && $0.endDate != nil }, by: { $0.plannedSlot(in: context)?.id }) {
            guard group.key != nil, group.value.count > 1, let slot = group.value.min(by: { $0.startDate < $1.startDate })?.plannedSlot(in: context),
                  Set(group.value.map { $0.place?.uid }).count == 1 else { continue }
            let spans: [DateInterval] = group.value.compactMap { (s: WorkSession) -> DateInterval? in
                s.endDate.map { DateInterval(start: s.startDate, end: max($0, s.startDate)) }
            }
            guard DetectionPlanning.followsTogether(spans, slot: slot) else { continue }
            for session in group.value {
                session.confirm(asPlanned: slot, base: base)
                NotificationCoordinator.sessionAnswered(session.uid)
                count += 1
            }
        }
        for session in waiting where !session.isConfirmed && !guessed.contains(session.uid.uuidString) {
            guard let end = session.endDate, let slot = session.plannedSlot(in: context),
                  DetectionPlanning.follows(start: session.startDate, end: end, slot: slot) else { continue }
            session.confirm(asPlanned: slot, base: base)
            NotificationCoordinator.sessionAnswered(session.uid)
            count += 1
        }
        return count > 0 && !context.saveOrReport() ? 0 : count
    }
}
