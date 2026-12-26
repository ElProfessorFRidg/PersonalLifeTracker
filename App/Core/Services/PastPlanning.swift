import Foundation
import SwiftData

/// Un planning passé que tu ajoutes devient des heures faites, et les suit : modifié, déplacé, supprimé ou en congé.
/// Une session que tu as corrigée, annotée ou supprimée n'est plus jamais touchée.
@MainActor
enum PastPlanning {
    static let key: String = "plt.planning.pastLogged"

    /// `dropsOrphans` : tu viens de supprimer des créneaux, leurs heures partent avec. Renvoie les créneaux comptés comme faits.
    @discardableResult
    static func sync(in context: ModelContext, dropsOrphans: Bool = false, now: Date = Date(), calendar: Calendar = Calendar.current,
                     defaults: UserDefaults = UserDefaults.standard) -> Set<UUID> {
        if DemoMode.shared.isOn { return [] }
        guard let shifts = try? context.fetch(FetchDescriptor<PlannedShift>()),
              let sessions = try? context.fetch(FetchDescriptor<WorkSession>()),
              let leaves = try? context.fetch(FetchDescriptor<LeaveEntry>()) else { return [] }
        let records: [UUID: PastPlanningRules.Record] = load(defaults)
        // Un planning en photo n'a pas de lieu : celui du contrat, ou de ton seul taf. Un lieu déjà donné ne change plus.
        var facts: [ShiftFact] = shifts.map { (s: PlannedShift) -> ShiftFact in
            ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: s.placeUID ?? records[s.uid]?.place,
                      employerID: s.employerUID, source: s.sourceRaw, note: s.note, createdAt: s.createdAt)
        }
        if facts.contains(where: { $0.placeID == nil && $0.activity == .work }) {
            // Une session supprimée ou reprise par toi ne doit pas revenir parce que son créneau a trouvé un lieu.
            let untouched: Set<UUID> = Set(sessions.filter { isUntouched($0) }.map { $0.uid })
            let settled: Set<UUID> = Set(records.filter { (record: (key: UUID, value: PastPlanningRules.Record)) -> Bool in
                !(record.value.session.map { untouched.contains($0) } ?? false)
            }.keys)
            facts = zip(facts, withPlaces(facts, context: context, calendar: calendar)).map { settled.contains($0.id) ? $0 : $1 }
        }
        let known: [PastPlanningRules.Known] = sessions.map { (s: WorkSession) -> PastPlanningRules.Known in
            PastPlanningRules.Known(id: s.uid, start: s.startDate, end: s.endDate, isUntouched: isUntouched(s))
        }
        let away: [LeaveFact] = leaves.map { (l: LeaveEntry) -> LeaveFact in
            LeaveFact(id: l.uid, startDay: l.startDay, endDay: l.endDay, kind: l.kindRaw, employerID: l.employerUID)
        }
        let refused: Set<String> = Set(PlannedWorkDismissals.decode(defaults.data(forKey: PlannedWorkDismissals.key) ?? Data()).keys)
        let change: PastPlanningRules.Change = PastPlanningRules.change(shifts: facts, sessions: known, records: records, leaves: away, refused: refused,
                                                                        dropsOrphans: dropsOrphans, now: now, calendar: calendar)
        if change.records == records && change.added.isEmpty && change.moved.isEmpty && change.removed.isEmpty { return [] }

        for item in change.added {
            let session: WorkSession = make(activity: item.activity, start: item.start, end: item.end, placeUID: item.place, context: context)
            session.uid = item.session
            context.insert(session)
        }
        for item in change.moved {
            guard let session = sessions.first(where: { $0.uid == item.session }) else { continue }
            session.activity = item.activity
            session.startDate = item.start
            session.endDate = item.end
            session.chosenStart = item.start
            session.chosenEnd = item.end
            session.place = place(item.place, context: context)
        }
        for session in sessions where change.removed.contains(session.uid) { context.delete(session) }
        guard context.saveOrReport() else { return [] }
        save(change.records, defaults)
        SeenShifts.markHandled(change.added.map { $0.shift }, defaults: defaults)
        return Set(change.added.map { $0.shift })
    }

    /// Session d'après le planning : les heures prévues sont exactes, 7 h 30 n'est pas une heure « à choisir ».
    static func make(activity: ActivityType, start: Date, end: Date, placeUID: UUID?, context: ModelContext) -> WorkSession {
        let session: WorkSession = WorkSession(activity: activity, start: start, end: end, place: place(placeUID, context: context),
                                               source: .planning, isConfirmed: true)
        session.chosenStart = start
        session.chosenEnd = end
        return session
    }

    /// Lieu d'un créneau : le sien, sinon celui de ton contrat ou de ton seul taf.
    static func placeUID(of shift: PlannedShift, context: ModelContext, calendar: Calendar = Calendar.current) -> UUID? {
        let fact: ShiftFact = ShiftFact(id: shift.uid, start: shift.start, end: shift.end, activity: shift.activity, placeID: shift.placeUID,
                                        employerID: shift.employerUID)
        return fact.placeID ?? withPlaces([fact], context: context, calendar: calendar).first?.placeID
    }

    private static func withPlaces(_ shifts: [ShiftFact], context: ModelContext, calendar: Calendar) -> [ShiftFact] {
        guard var known = try? FactsBuilder.load(context: context, base: .exact) else { return shifts }
        known.shifts = shifts
        return known.withShiftPlaces(calendar: calendar).shifts
    }

    private static func isUntouched(_ s: WorkSession) -> Bool {
        return s.source == .planning && s.isConfirmed && s.note.isEmpty && s.chosenStart == s.startDate && s.chosenEnd == s.endDate
            && BreakStore.shared.breaks(for: s.uid).isEmpty
    }

    private static func place(_ uid: UUID?, context: ModelContext) -> Place? {
        guard let uid = uid else { return nil }
        return (try? context.fetch(FetchDescriptor<Place>(predicate: #Predicate<Place> { $0.uid == uid })))?.first
    }

    private static func load(_ defaults: UserDefaults) -> [UUID: PastPlanningRules.Record] {
        guard let data = defaults.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([UUID: PastPlanningRules.Record].self, from: data)) ?? [:]
    }

    private static func save(_ records: [UUID: PastPlanningRules.Record], _ defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: key) }
    }
}
