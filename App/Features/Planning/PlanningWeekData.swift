import Foundation
import SwiftData

/// Tout ce que l'onglet Planning affiche pour une semaine, calculé une fois par rendu avec les règles existantes.
struct PlanningWeekData {
    let week: DateInterval
    let facts: AppFacts
    let busy: [PlanningBusy]
    /// Conflits de la semaine affichée.
    let clashes: [PlanningClash]
    /// Conflit le plus proche, toutes semaines confondues (28 jours).
    let nearest: PlanningClash?
    let pieces: [PlanningWeekPiece]
    /// Totaux de la semaine : le même calcul que l'onglet Stats.
    let totals: StatsResult
    let balance: PlanningContractBalance?
    let now: Date

    private let calendar: Calendar

    init(facts: AppFacts, weekStart: Date, active: Set<String>, now: Date, calendar: Calendar) {
        let end: Date = PlanningRules.shiftWeek(weekStart, by: 1, calendar: calendar)
        let interval: DateInterval = DateInterval(start: weekStart, end: end)
        let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: snapshot, active: active,
                                                      from: weekStart, days: 7, calendar: calendar)
        // Un créneau de la veille peut finir dans la semaine.
        let near: [ShiftFact] = facts.shifts.filter { $0.end > weekStart && $0.start < end }
        let occupied: [PlanningBusy] = PlanningWeekRules.busy(shifts: near, classes: classes, leaves: facts.leaves, calendar: calendar)
        let found: [PlanningClash] = PlanningWeekRules.clashes(shifts: near, classes: classes, leaves: facts.leaves,
                                                               ignored: snapshot.decidedConflicts, now: max(now, weekStart), calendar: calendar)
        let coming: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: snapshot, active: active,
                                                     from: now, days: ClassWorkRules.horizonDays, calendar: calendar)
        let limit: Date = now.addingTimeInterval(Double(ClassWorkRules.horizonDays) * 86_400)
        let sessions: [SessionFact] = facts.sessions(in: interval, now: now)
        let inputs: [DaySessionInput] = sessions.filter { $0.isConfirmed }.map { (s: SessionFact) -> DaySessionInput in
            DaySessionInput(id: s.id, start: s.start, end: s.end, activity: s.activity,
                            chosenStart: s.chosenStart, chosenEnd: s.chosenEnd, unpaid: s.unpaid)
        }
        let result: StatsResult = StatsAggregator.aggregate(period: .week, reference: weekStart, inputs: inputs,
                                                            base: facts.base, now: now, calendar: calendar)
        let day: Date = now >= weekStart && now < end ? now : weekStart

        self.week = interval
        self.facts = facts
        self.busy = occupied
        self.clashes = found
        self.nearest = PlanningWeekRules.clashes(shifts: facts.shifts.filter { $0.end > now && $0.start < limit }, classes: coming,
                                                 leaves: facts.leaves, ignored: snapshot.decidedConflicts, now: now, calendar: calendar).first
        self.pieces = PlanningWeekRules.pieces(weekStart: weekStart, busy: occupied, sessions: sessions,
                                               conflictIDs: Set(found.map { $0.shift.id }), now: now, calendar: calendar)
        self.totals = result
        if let contract = facts.contract(on: day, calendar: calendar), contract.weeklyHours > 0 {
            self.balance = PlanningContractBalance(
                doneMinutes: result.workSeconds / 60,
                plannedMinutes: PlanningWeekRules.upcomingMinutes(.work, busy: occupied, week: interval, now: now),
                contractMinutes: Int((contract.weeklyHours * 60).rounded()))
        } else {
            self.balance = nil
        }
        self.now = now
        self.calendar = calendar
    }

    var workDone: Int { return totals.workSeconds / 60 }
    var studyDone: Int { return totals.studySeconds / 60 }
    var workUpcoming: Int { return PlanningWeekRules.upcomingMinutes(.work, busy: busy, week: week, now: now) }
    var workPlanned: Int { return PlanningWeekRules.plannedMinutes(.work, busy: busy, week: week) }
    var studyPlanned: Int { return PlanningWeekRules.plannedMinutes(.education, busy: busy, week: week) }

    /// Premier jour touché par le conflit.
    func clash(on day: Date) -> PlanningClash? {
        return clashes.first(where: { calendar.isDate($0.shift.start, inSameDayAs: day) })
    }

    func leaves(on day: Date) -> [LeaveFact] {
        return facts.leaves.filter { PlanningRules.leaveCovers(day: day, startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }
    }

    /// Horaires qui sortent du conflit en laissant le trajet déjà mesuré entre les lieux.
    func moves(for clash: PlanningClash) -> [PlanningMove] {
        let routes: [QuoRoute] = QuoTravelRules.routes(facts: facts)
        return PlanningWeekRules.moves(for: clash.shift, busy: busy, travel: { (from: UUID?, to: UUID?) -> Int? in
            PlanningWeekRules.knownTravel(from: from, to: to, routes: routes)
        }, now: now, calendar: calendar)
    }
}

/// Changements du planning, tous annulables.
@MainActor
enum PlanningActions {
    static func shift(_ id: UUID, context: ModelContext) -> PlannedShift? {
        var request: FetchDescriptor<PlannedShift> = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.uid == id })
        request.fetchLimit = 1
        return (try? context.fetch(request))?.first
    }

    static func move(_ id: UUID, start: Date, end: Date, message: String, context: ModelContext, undo: UndoCenter?) {
        guard let target = shift(id, context: context) else { return }
        let oldStart: Date = target.start
        let oldEnd: Date = target.end
        target.start = start
        target.end = end
        context.saveOrReport()
        undo?.register(message: message) {
            guard let back = shift(id, context: context) else { return }
            back.start = oldStart
            back.end = oldEnd
            context.saveOrReport()
        }
    }

    static func delete(_ target: PlannedShift, context: ModelContext, undo: UndoCenter?) {
        let uid: UUID = target.uid
        let created: Date = target.createdAt
        let copy: PlannedShift = PlannedShift(start: target.start, end: target.end, activity: target.activity,
                                              placeUID: target.placeUID, employerUID: target.employerUID,
                                              source: target.sourceRaw, note: target.note)
        context.delete(target)
        context.saveOrReport()
        undo?.register(message: "Créneau supprimé") {
            copy.uid = uid
            copy.createdAt = created
            context.insert(copy)
            context.saveOrReport()
        }
    }

    /// Conflit de cours marqué réglé, dans la mémoire de l'écran « Cours ou travail ».
    static func setSettled(_ clash: PlanningClash, _ isSettled: Bool) {
        let defaults: UserDefaults = UserDefaults.standard
        var known: Set<String> = Set(defaults.stringArray(forKey: EcoleSnapshotLoader.decidedKey) ?? [])
        if isSettled { known.insert(clash.settledKey) } else { known.remove(clash.settledKey) }
        defaults.set(Array(known), forKey: EcoleSnapshotLoader.decidedKey)
    }

    private static func leave(_ id: UUID, context: ModelContext) -> LeaveEntry? {
        var request: FetchDescriptor<LeaveEntry> = FetchDescriptor<LeaveEntry>(predicate: #Predicate<LeaveEntry> { $0.uid == id })
        request.fetchLimit = 1
        return (try? context.fetch(request))?.first
    }

    static func deleteLeave(_ id: UUID, context: ModelContext, undo: UndoCenter?) {
        guard let target = leave(id, context: context) else { return }
        let copy: LeaveEntry = LeaveEntry(startDay: target.startDay, endDay: target.endDay, kindRaw: target.kindRaw,
                                          note: target.note, employerUID: target.employerUID)
        context.delete(target)
        context.saveOrReport()
        undo?.register(message: "Congé supprimé") {
            copy.uid = id
            context.insert(copy)
            context.saveOrReport()
        }
    }

    /// Annule un congé tout juste posé.
    static func removeLeave(_ id: UUID, context: ModelContext) {
        guard let target = leave(id, context: context) else { return }
        context.delete(target)
        context.saveOrReport()
    }
}
