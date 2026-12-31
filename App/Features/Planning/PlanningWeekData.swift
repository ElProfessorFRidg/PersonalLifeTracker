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
    /// La même semaine en liste, sept jours.
    let days: [PlanningWeekDay]
    /// Sessions qui touchent la semaine.
    let sessions: [SessionFact]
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

        self.week = interval
        self.facts = facts
        self.busy = occupied
        self.sessions = sessions
        self.clashes = found
        self.nearest = PlanningWeekRules.clashes(shifts: facts.shifts.filter { $0.end > now && $0.start < limit }, classes: coming,
                                                 leaves: facts.leaves, ignored: snapshot.decidedConflicts, now: now, calendar: calendar).first
        self.pieces = PlanningWeekRules.pieces(weekStart: weekStart, busy: occupied, sessions: sessions,
                                               conflictIDs: Set(found.map { $0.shift.id }), now: now, calendar: calendar)
        let log: PlaceVisitLog? = weekStart <= now ? PlaceVisitLog() : nil
        let workPlaces: [PlaceFact] = facts.places.filter { $0.type == .taf }
        let refused: Data = UserDefaults.standard.data(forKey: PlannedWorkDismissals.key) ?? Data()
        self.days = PlanningWeekLines.days(week: interval, busy: occupied, sessions: sessions,
                                           visits: { (id: UUID) -> [PlaceVisitObservation] in log?.visits(id) ?? [] },
                                           skipped: Set(PlannedWorkDismissals.decode(refused).keys),
                                           conflictIDs: Set(found.map { $0.shift.id }), onlyWorkPlace: workPlaces.count == 1 ? workPlaces[0].id : nil,
                                           base: facts.base, now: now, calendar: calendar)
        self.totals = result
        // Mêmes heures attendues que Mon contrat, congés compris.
        if let target = ContractHoursInputs.target(facts: facts, week: interval, now: now, calendar: calendar) {
            self.balance = PlanningContractBalance(
                doneMinutes: result.workSeconds / 60,
                plannedMinutes: PlanningWeekRules.upcomingMinutes(.work, busy: occupied, week: interval, now: now),
                contractMinutes: target.minutes, isLackExcused: target.isLackExcused)
        } else {
            self.balance = nil
        }
        self.now = now
        self.calendar = calendar
    }

    /// Arrivée et départ mesurés pendant ce créneau.
    func seen(_ shiftID: UUID) -> DateInterval? {
        return days.flatMap { $0.lines }.first(where: { $0.shiftID == shiftID })?.seen
    }

    /// Tu as répondu que tu n'y étais pas.
    func isSkipped(_ shiftID: UUID) -> Bool {
        return days.contains(where: { $0.lines.contains(where: { $0.shiftID == shiftID && $0.state == .skipped }) })
    }

    /// Premier jour touché par le conflit.
    func clash(on day: Date) -> PlanningClash? {
        return clashes.first(where: { calendar.isDate($0.shift.start, inSameDayAs: day) })
    }

    /// Le créneau prévu de cette session, s'il n'y en a qu'un.
    func match(_ id: UUID, minutes: Int) -> PlannedMatch? {
        guard let fact = sessions.first(where: { $0.id == id }) else { return nil }
        return PlanningEditRules.match(session: fact, minutes: minutes, sessions: sessions, busy: busy)
    }

    /// Prévu ce jour-là, de `from` à minuit (tout le jour par défaut). Un créneau de nuit est coupé à minuit.
    func plannedMinutes(on day: Date, from: Date = Date.distantPast) -> Int {
        let slots: [PlanSlot] = busy.filter { $0.end > from }.map { (b: PlanningBusy) -> PlanSlot in
            PlanSlot(id: b.shiftID ?? UUID(), start: max(b.start, from), end: b.end, activity: b.activity)
        }
        return PlanningRules.plannedMinutes(day: day, slots: slots, calendar: calendar)
    }

    func doneMinutes(on day: Date) -> Int {
        return (totals.days.first(where: { calendar.isDate($0.day, inSameDayAs: day) })?.totalSeconds ?? 0) / 60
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

/// Pourquoi le créneau n'a pas été fait.
enum PlanningAbsence: String, CaseIterable, Identifiable {
    case closed = "Magasin fermé, férié"
    case leave = "En congé"
    case sick = "Malade"
    case cancelled = "Créneau annulé"
    case swapped = "Remplacé ou échangé"
    case other = "Autre raison"

    var id: String { return rawValue }

    /// « Magasin fermé » seulement un jour férié.
    static func choices(on day: Date) -> [PlanningAbsence] {
        return SchoolCalendarRules.isPublicHoliday(day, calendar: Calendar.current) ? allCases : allCases.filter { $0 != .closed }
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
        PastPlanning.sync(in: context)
        undo?.register(message: message) {
            guard let back = shift(id, context: context) else { return }
            back.start = oldStart
            back.end = oldEnd
            context.saveOrReport()
            PastPlanning.sync(in: context)
        }
    }

    /// Pose tout le taf d'un jour sur un autre. Un seul « Annuler ». Faux si rien n'a bougé.
    static func moveDay(_ day: Date, to target: Date, shifts: [PlannedShift], context: ModelContext, undo: UndoCenter?) -> Bool {
        let calendar: Calendar = PlanningSupport.calendar
        guard let moved = PlanningEditRules.moved(shifts.map { $0.planSlot }, from: day, to: target, now: Date(), calendar: calendar) else { return false }
        var old: [(id: UUID, start: Date, end: Date)] = []
        for slot in moved {
            guard let item = shift(slot.id, context: context) else { continue }
            old.append((id: slot.id, start: item.start, end: item.end))
            item.start = slot.start
            item.end = slot.end
        }
        context.saveOrReport()
        PastPlanning.sync(in: context)
        undo?.register(message: "Taf déplacé au \(DonneesText.dayTitle(target, calendar: calendar))") {
            for before in old {
                guard let back = shift(before.id, context: context) else { continue }
                back.start = before.start
                back.end = before.end
            }
            context.saveOrReport()
            PastPlanning.sync(in: context)
        }
        return true
    }

    /// Pose le créneau sur l'horaire proposé.
    static func apply(_ move: PlanningMove, to clash: PlanningClash, context: ModelContext, undo: UndoCenter?) {
        let hours: String = PlanningSupport.range(start: move.start, end: move.end)
        self.move(clash.shift.id, start: move.start, end: move.end, message: "Taf de \(hours)", context: context, undo: undo)
    }

    /// Employeur du lieu choisi, pour que la paie prévue aille au bon contrat.
    static func employerUID(place: UUID?, start: Date, end: Date, contracts: [Contract]) -> UUID? {
        guard let place = place else { return nil }
        let day: Date = PlanningSupport.calendar.startOfDay(for: start)
        return contracts.first(where: { (c: Contract) -> Bool in
            c.placeUIDs.contains(place) && c.startDate <= end && (c.endDate ?? Date.distantFuture) >= day
        })?.employer?.uid
    }

    /// Ajoute des créneaux d'un coup. Annuler les retire tous.
    static func add(_ created: [PlannedShift], message: String, context: ModelContext, undo: UndoCenter?) {
        if created.isEmpty { return }
        let ids: [UUID] = created.map { $0.uid }
        for item in created { context.insert(item) }
        context.saveOrReport()
        // Déjà passé et vu sur place : tes vraies heures. Sinon celles du planning.
        let seen: [UUID] = SeenShifts.sync(in: context)
        let done: Int = seen.count + PastPlanning.sync(in: context).intersection(ids).count
        let suffix: String = done == 0 ? "" : (done == 1 ? ", compté comme fait" : ", \(done) comptés comme faits")
        undo?.register(message: message + suffix) {
            for id in ids {
                if let back = shift(id, context: context) { context.delete(back) }
            }
            for item in (try? context.fetch(FetchDescriptor<WorkSession>())) ?? [] where seen.contains(item.uid) { context.delete(item) }
            context.saveOrReport()
            PastPlanning.sync(in: context, dropsOrphans: true)
        }
    }

    /// Modifie un créneau. Annuler remet tout ce qu'il contenait.
    static func update(_ target: PlannedShift, start: Date, end: Date, activity: ActivityType, placeUID: UUID?, employerUID: UUID?,
                       note: String, context: ModelContext, undo: UndoCenter?) {
        let id: UUID = target.uid
        let old: (start: Date, end: Date, activity: String, place: UUID?, employer: UUID?, note: String) =
            (target.start, target.end, target.activityRaw, target.placeUID, target.employerUID, target.note)
        target.start = start
        target.end = end
        target.activityRaw = activity.rawValue
        target.placeUID = placeUID
        target.employerUID = employerUID
        target.note = note
        context.saveOrReport()
        PastPlanning.sync(in: context)
        undo?.register(message: "Créneau modifié") {
            guard let back = shift(id, context: context) else { return }
            back.start = old.start
            back.end = old.end
            back.activityRaw = old.activity
            back.placeUID = old.place
            back.employerUID = old.employer
            back.note = old.note
            context.saveOrReport()
            PastPlanning.sync(in: context)
        }
    }

    /// Copie une semaine sans doubler ce qui est déjà là. Rend le nombre de créneaux ajoutés.
    @discardableResult
    static func copyWeek(_ shifts: [PlannedShift], from source: Date, to targets: [Date], context: ModelContext, undo: UndoCenter?) -> Int {
        let plan: PlanningCopyPlan = PlanningEditRules.copyPlan(slots: shifts.map { $0.planSlot }, from: source, to: targets,
                                                                calendar: PlanningSupport.calendar)
        let created: [PlannedShift] = plan.items.compactMap { (item: PlanningCopyItem) -> PlannedShift? in
            guard let model = shifts.first(where: { $0.uid == item.sourceID }) else { return nil }
            return PlannedShift(start: item.start, end: item.end, activity: model.activity, placeUID: model.placeUID,
                                employerUID: model.employerUID, source: "manual", note: model.note)
        }
        add(created, message: DonneesText.plural(created.count, "créneau copié", "créneaux copiés"), context: context, undo: undo)
        return created.count
    }

    /// Pose les créneaux d'une semaine type. Un seul « Annuler ».
    static func fill(_ items: [PlanningCycleItem], context: ModelContext, undo: UndoCenter?) {
        let created: [PlannedShift] = items.map { (item: PlanningCycleItem) -> PlannedShift in
            PlannedShift(start: item.start, end: item.end, activity: item.activity, placeUID: item.placeID, employerUID: item.employerID, source: "rotation")
        }
        add(created, message: DonneesText.plural(created.count, "créneau ajouté", "créneaux ajoutés"), context: context, undo: undo)
    }

    /// Le créneau a été fait : une session aux heures données. Faux si une session y est déjà, rien n'est alors ajouté.
    static func logSession(_ target: PlannedShift, interval: DateInterval, context: ModelContext, undo: UndoCenter?) -> Bool {
        guard let id = insertSession(target, interval: interval, context: context) else { return false }
        context.saveOrReport()
        undo?.register(message: "Session ajoutée") {
            let found: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.uid == id }))) ?? []
            for item in found { context.delete(item) }
            context.saveOrReport()
        }
        return true
    }

    /// Tout ce qui attend une réponse dans la semaine devient fait : créneaux aux heures vues ou prévues, sessions détectées confirmées.
    /// Un seul « Annuler ».
    static func tickAll(_ lines: [PlanningWeekLine], base: CalculationBase, context: ModelContext, undo: UndoCenter?) {
        struct Before {
            let id: UUID
            let start: Date?
            let end: Date?
        }
        let waiting: [WorkSession] = lines.filter { $0.state == .toConfirm }.compactMap { (line: PlanningWeekLine) -> WorkSession? in
            line.sessionID.flatMap { SessionControls.find($0, in: context) }
        }
        let before: [Before] = waiting.map { (s: WorkSession) -> Before in Before(id: s.uid, start: s.chosenStart, end: s.chosenEnd) }
        if let batch = SessionConfirmRules.batches(waiting.map { (s: WorkSession) -> PendingSession in s.pending }, base: base).first {
            var hasFailed: Bool = false
            SessionControls.confirmAll(batch, sessions: waiting, isRealChoice: false, context: context, undo: nil,
                                       report: { (message: String?) in hasFailed = message != nil })
            if hasFailed { return }
        }
        var created: [UUID] = []
        for line in lines where line.state == .missed {
            guard let shift = line.shiftID.flatMap({ self.shift($0, context: context) }), let hours = line.doneHours,
                  let id = insertSession(shift, interval: hours, context: context) else { continue }
            created.append(id)
        }
        let count: Int = created.count + before.count
        if count == 0 { return }
        context.saveOrReport()
        undo?.register(message: DonneesText.plural(count, "créneau fait", "créneaux faits")) {
            let known: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>())) ?? []
            for session in known where created.contains(session.uid) { context.delete(session) }
            for item in before {
                guard let session = known.first(where: { $0.uid == item.id }) else { continue }
                session.isConfirmed = false
                session.chosenStart = item.start
                session.chosenEnd = item.end
            }
            context.saveOrReport()
        }
    }

    /// Ajoute la session d'un créneau, sans enregistrer. Nil si une autre session est déjà là.
    private static func insertSession(_ target: PlannedShift, interval: DateInterval, context: ModelContext) -> UUID? {
        let start: Date = interval.start
        let end: Date = interval.end
        let known: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate < end }))) ?? []
        if known.contains(where: { ($0.endDate ?? Date()) > start }) { return nil }
        let session: WorkSession = PastPlanning.make(activity: target.activity, start: start, end: end,
                                                     placeUID: PastPlanning.placeUID(of: target, context: context), context: context)
        context.insert(session)
        SeenShifts.markHandled([target.uid])
        return session.uid
    }

    /// Tu n'y étais pas : chaque réponse met le planning à jour.
    static func markAbsent(_ target: PlannedShift, reason: PlanningAbsence, context: ModelContext, undo: UndoCenter?) {
        let day: Date = PlanningSupport.calendar.startOfDay(for: target.start)
        switch reason {
        case .closed:
            let contracts: [ContractFact] = ((try? context.fetch(FetchDescriptor<Contract>())) ?? []).map { PaieData.fact($0) }
            let own: ContractFact? = contracts.last { (c: ContractFact) -> Bool in
                (target.employerUID == nil || c.employerID == target.employerUID) && c.start <= target.start && (c.end ?? Date.distantFuture) >= day
            }
            let isPaid: Bool = own.map { ClosedHolidays.paidFrom(day, contract: $0, contracts: contracts, calendar: PlanningSupport.calendar) == nil } ?? true
            let kind: LeaveKindChoice = isPaid ? .holiday : .unpaid
            addLeave(from: day, to: day, kind: kind.rawValue, note: isPaid ? "" : "Férié, fermé", employerUID: target.employerUID, message: "Férié noté",
                     context: context, undo: undo)
        case .leave:
            addLeave(from: day, to: day, kind: "paid", employerUID: target.employerUID, message: "Congé posé", context: context, undo: undo)
        case .sick:
            addLeave(from: day, to: day, kind: "sick", employerUID: target.employerUID, message: "Maladie notée", context: context, undo: undo)
        case .cancelled, .swapped:
            delete(target, context: context, undo: undo)
        case .other:
            let key: String = PlannedWorkDismissals.id(shift: target.uid, start: target.start, end: target.end)
            PlannedWorkDismissals.add(key, reason: reason.rawValue, now: Date())
            undo?.register(message: "C'est noté") { PlannedWorkDismissals.remove(key) }
        }
    }

    /// Pose un congé sur ces jours, annulable.
    static func addLeave(from startDay: Date, to endDay: Date, kind: String, note: String = "", employerUID: UUID? = nil, message: String,
                         context: ModelContext, undo: UndoCenter?) {
        let entry: LeaveEntry = LeaveEntry(startDay: startDay, endDay: endDay, kindRaw: kind, note: note, employerUID: employerUID)
        let id: UUID = entry.uid
        context.insert(entry)
        context.saveOrReport()
        PastPlanning.sync(in: context)
        undo?.register(message: message) { removeLeave(id, context: context) }
    }

    static func delete(_ target: PlannedShift, context: ModelContext, undo: UndoCenter?) {
        delete([target], message: "Créneau supprimé", context: context, undo: undo)
    }

    /// Un seul « Annuler » pour tous.
    static func delete(_ targets: [PlannedShift], message: String, context: ModelContext, undo: UndoCenter?) {
        let copies: [PlannedShift] = targets.map { (target: PlannedShift) -> PlannedShift in
            let copy: PlannedShift = PlannedShift(start: target.start, end: target.end, activity: target.activity, placeUID: target.placeUID,
                                                  employerUID: target.employerUID, source: target.sourceRaw, note: target.note)
            copy.uid = target.uid
            copy.createdAt = target.createdAt
            return copy
        }
        for target in targets { context.delete(target) }
        context.saveOrReport()
        PastPlanning.sync(in: context, dropsOrphans: true)
        undo?.register(message: message) {
            for copy in copies { context.insert(copy) }
            context.saveOrReport()
            PastPlanning.sync(in: context)
        }
    }

    /// Ce que ta phrase change. Faux si le créneau n'est plus là.
    static func apply(_ change: PlanChange, context: ModelContext, undo: UndoCenter?) -> Bool {
        let found: [PlannedShift] = change.shifts.compactMap { shift($0.id, context: context) }
        guard let first = found.first else { return false }
        if let new = change.moved {
            move(first.uid, start: new.start, end: new.end, message: "\(change.name) de \(PlanningSupport.range(start: new.start, end: new.end))", context: context, undo: undo)
        } else {
            delete(found, message: "\(change.name) enlevé du planning", context: context, undo: undo)
        }
        return true
    }

    /// Conflit de cours marqué réglé, dans la mémoire de l'écran « Cours ou travail ».
    static func setSettled(_ clash: PlanningClash, _ isSettled: Bool) {
        let defaults: UserDefaults = UserDefaults.standard
        var known: Set<String> = Set(defaults.stringArray(forKey: EcoleSnapshotLoader.decidedKey) ?? [])
        if isSettled { known.insert(clash.settledKey) } else { known.remove(clash.settledKey) }
        defaults.set(Array(known), forKey: EcoleSnapshotLoader.decidedKey)
    }

    static func leave(_ id: UUID, context: ModelContext) -> LeaveEntry? {
        var request: FetchDescriptor<LeaveEntry> = FetchDescriptor<LeaveEntry>(predicate: #Predicate<LeaveEntry> { $0.uid == id })
        request.fetchLimit = 1
        return (try? context.fetch(request))?.first
    }

    static func updateLeave(_ id: UUID, from startDay: Date, to endDay: Date, kind: String, note: String, employerUID: UUID?,
                            context: ModelContext, undo: UndoCenter?) {
        guard let target = leave(id, context: context) else { return }
        let old: (start: Date, end: Date, kind: String, note: String, employer: UUID?) =
            (target.startDay, target.endDay, target.kindRaw, target.note, target.employerUID)
        target.startDay = startDay
        target.endDay = endDay
        target.kindRaw = kind
        target.note = note
        target.employerUID = employerUID
        context.saveOrReport()
        PastPlanning.sync(in: context)
        undo?.register(message: "Congé modifié") {
            guard let back = leave(id, context: context) else { return }
            back.startDay = old.start
            back.endDay = old.end
            back.kindRaw = old.kind
            back.note = old.note
            back.employerUID = old.employer
            context.saveOrReport()
        }
    }

    static func deleteLeave(_ id: UUID, context: ModelContext, undo: UndoCenter?) {
        guard let target = leave(id, context: context) else { return }
        let created: Date = target.createdAt
        let copy: LeaveEntry = LeaveEntry(startDay: target.startDay, endDay: target.endDay, kindRaw: target.kindRaw,
                                          note: target.note, employerUID: target.employerUID)
        context.delete(target)
        context.saveOrReport()
        PastPlanning.sync(in: context)
        undo?.register(message: "Congé supprimé") {
            copy.uid = id
            copy.createdAt = created
            context.insert(copy)
            context.saveOrReport()
        }
    }

    /// Férié fermé : les heures que tu aurais faites, et le jour payé ou non. Un seul « Annuler » retire tout.
    static func closeHoliday(_ holiday: ClosedHoliday, context: ModelContext, undo: UndoCenter?) {
        let kind: LeaveKindChoice = holiday.isPaid ? .holiday : .unpaid
        let entry: LeaveEntry = LeaveEntry(startDay: holiday.day, endDay: holiday.day, kindRaw: kind.rawValue, note: holiday.isPaid ? "" : "Férié, fermé",
                                           employerUID: holiday.employerID)
        // Le jour d'abord : un créneau passé sans lui serait compté comme travaillé.
        context.insert(entry)
        var added: UUID? = nil
        if holiday.shiftID == nil {
            let shift: PlannedShift = PlannedShift(start: holiday.start, end: holiday.end, activity: .work, placeUID: holiday.placeID, employerUID: holiday.employerID)
            context.insert(shift)
            added = shift.uid
        }
        context.saveOrReport()
        PastPlanning.sync(in: context)
        let id: UUID = entry.uid
        undo?.register(message: "\(holiday.name), fermé") {
            if let uid = added, let back = shift(uid, context: context) { context.delete(back) }
            context.saveOrReport()
            removeLeave(id, context: context)
        }
    }

    /// Annule un congé tout juste posé.
    private static func removeLeave(_ id: UUID, context: ModelContext) {
        guard let target = leave(id, context: context) else { return }
        context.delete(target)
        context.saveOrReport()
        PastPlanning.sync(in: context)
    }
}

extension PersonalMoment {
    /// Perso : sans lieu ni employeur, jamais compté comme du taf.
    var shift: PlannedShift { return PlannedShift(start: start, end: end, activity: .personal, source: Appointments.source, note: name) }

    /// Une fois par semaine s'il revient.
    var shifts: [PlannedShift] {
        return all.map { PlannedShift(start: $0.start, end: $0.end, activity: .personal, source: Appointments.source, note: name) }
    }
}
