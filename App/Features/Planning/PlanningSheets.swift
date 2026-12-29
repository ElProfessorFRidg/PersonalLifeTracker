import SwiftUI
import SwiftData

/// Feuilles ouvertes depuis le Planning. Une seule à la fois.
enum PlanningSheet: Identifiable {
    /// `isPicked` : ce jour est déjà choisi, il ne reste que les heures à vérifier.
    case add(Date, isPicked: Bool)
    /// Formulaire complet : autre activité, note, plusieurs jours.
    case addFull(Date, draft: PlanningDraft?)
    /// Un créneau : ses heures, « Fait » s'il attend une réponse. `seen` : arrivée et départ vus par la position.
    case shift(PlannedShift, seen: DateInterval?, isWaiting: Bool)
    /// `hours` : heures déjà réglées, pas encore enregistrées.
    case edit(PlannedShift, hours: DateInterval? = nil)
    /// Le même créneau, un autre jour.
    case duplicate(PlannedShift)
    /// Session à saisir quand les heures prévues croisent une session déjà notée.
    case log(PlannedShift, hours: DateInterval? = nil)
    case leave(Date)
    case editLeave(UUID)
    case copy(Date)
    case clash(PlanningClash)
    case share(Date)

    var id: String {
        switch self {
        case .add: return "add"
        case .share: return "share"
        case .addFull: return "addFull"
        case .shift(let shift, _, _): return "shift-\(shift.uid.uuidString)"
        case .edit(let shift, _): return "edit-\(shift.uid.uuidString)"
        case .duplicate(let shift): return "duplicate-\(shift.uid.uuidString)"
        case .log(let shift, _): return "log-\(shift.uid.uuidString)"
        case .leave: return "leave"
        case .editLeave(let id): return "editLeave-\(id.uuidString)"
        case .copy: return "copy"
        case .clash(let clash): return "clash-\(clash.id.uuidString)"
        }
    }
}

/// Ce qui est ouvert par-dessus la semaine ou le jour.
struct PlanningRoute {
    var sheet: PlanningSheet? = nil
    var deleted: PlannedShift? = nil
    var absent: PlannedShift? = nil
    var deletedLeave: LeaveFact? = nil
    var showsSwaps: Bool = false
}

extension PlanningDayActions {
    /// Les mêmes actions depuis la semaine et depuis le jour.
    @MainActor
    static func standard(route: Binding<PlanningRoute>, day: Date, hasSwaps: Bool, context: ModelContext, undo: UndoCenter?) -> PlanningDayActions {
        let swap: (() -> Void)? = hasSwaps ? { route.wrappedValue.showsSwaps = true } : nil
        return PlanningDayActions(
            edit: { (shift: PlannedShift) in route.wrappedValue.sheet = .edit(shift) },
            duplicate: { (shift: PlannedShift) in route.wrappedValue.sheet = .duplicate(shift) },
            log: { (shift: PlannedShift) in
                guard shift.end > shift.start else { return }
                let interval: DateInterval = DateInterval(start: shift.start, end: shift.end)
                if !PlanningActions.logSession(shift, interval: interval, context: context, undo: undo) { route.wrappedValue.sheet = .log(shift) }
            },
            logAt: { (shift: PlannedShift, interval: DateInterval) in
                if !PlanningActions.logSession(shift, interval: interval, context: context, undo: undo) { route.wrappedValue.sheet = .log(shift) }
            },
            logOther: { (shift: PlannedShift) in route.wrappedValue.sheet = .log(shift) },
            absent: { (shift: PlannedShift) in route.wrappedValue.absent = shift },
            delete: { (shift: PlannedShift) in route.wrappedValue.deleted = shift },
            leave: { route.wrappedValue.sheet = .leave(day) },
            swap: swap,
            editLeave: { (leave: LeaveFact) in route.wrappedValue.sheet = .editLeave(leave.id) },
            deleteLeave: { (leave: LeaveFact) in route.wrappedValue.deletedLeave = leave })
    }
}

/// Feuilles, confirmations et échanges, communs à la semaine et au jour.
struct PlanningSheetHost: ViewModifier {
    @Environment(\.modelContext) private var context
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?

    @Binding var route: PlanningRoute
    let facts: AppFacts
    let now: Date
    /// Calculé seulement quand une feuille en a besoin.
    let horizon: () -> PlanningHorizonData
    let moves: (PlanningClash) -> [PlanningMove]
    /// Montre le jour où un créneau vient d'être enregistré.
    let show: (Date) -> Void
    /// Montre la semaine où des créneaux viennent d'être copiés.
    var showWeek: (Date) -> Void = { _ in }
    /// Ouvre le détail d'un jour. Nil : il est déjà à l'écran.
    var openDay: ((Date) -> Void)? = nil
    let refresh: () -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $route.sheet) { (item: PlanningSheet) in
                sheetContent(item)
            }
            .confirmationDialog("Supprimer ce créneau ?", isPresented: Binding<Bool>(
                get: { return route.deleted != nil },
                set: { (shown: Bool) in if !shown { route.deleted = nil } }
            ), titleVisibility: .visible, presenting: route.deleted) { (shift: PlannedShift) in
                Button("Supprimer", role: .destructive) { PlanningActions.delete(shift, context: context, undo: undoCenter) }
                Button("Annuler", role: .cancel) { }
            }
            .confirmationDialog("Pourquoi pas ?", isPresented: Binding<Bool>(
                get: { return route.absent != nil },
                set: { (shown: Bool) in if !shown { route.absent = nil } }
            ), titleVisibility: .visible, presenting: route.absent) { (shift: PlannedShift) in
                ForEach(PlanningAbsence.choices(on: shift.start)) { (reason: PlanningAbsence) in
                    Button(reason.rawValue) {
                        PlanningActions.markAbsent(shift, reason: reason, context: context, undo: undoCenter)
                        refresh()
                    }
                }
                Button("Annuler", role: .cancel) { }
            }
            .confirmationDialog("Supprimer ce congé ?", isPresented: Binding<Bool>(
                get: { return route.deletedLeave != nil },
                set: { (shown: Bool) in if !shown { route.deletedLeave = nil } }
            ), titleVisibility: .visible, presenting: route.deletedLeave) { (leave: LeaveFact) in
                Button("Supprimer", role: .destructive) { PlanningActions.deleteLeave(leave.id, context: context, undo: undoCenter) }
                Button("Annuler", role: .cancel) { }
            }
            .navigationDestination(isPresented: $route.showsSwaps) { EchSwapView() }
    }

    @ViewBuilder
    private func sheetContent(_ item: PlanningSheet) -> some View {
        switch item {
        case .add(let day, let isPicked):
            PlanningAddView(data: horizon(), day: day, isPicked: isPicked, openFull: { (day: Date, draft: PlanningDraft?) in route.sheet = .addFull(day, draft: draft) }, onSaved: show)
        case .addFull(let day, let draft):
            PlanningShiftEditView(shift: nil, defaultDay: day, hours: draft?.interval, place: draft?.placeID, onSaved: show)
        case .shift(let shift, let seen, let isWaiting):
            let clash: PlanningClash? = horizon().clash(shift.uid)
            PlanningShiftSheet(shift: shift, seen: seen, isWaiting: isWaiting, clash: clash, moves: clash.map { moves($0) } ?? [],
                               prep: ShiftPrep.of(shift.uid, facts: facts, now: now, calendar: PlanningSupport.calendar),
                               apply: { (move: PlanningMove) in if let clash = clash { apply(move, to: clash) } },
                               open: { (next: PlanningSheet) in route.sheet = next }, swap: swapAction,
                               openDay: openDay.map { (open: @escaping (Date) -> Void) -> (() -> Void) in
                                   return {
                                       route.sheet = nil
                                       open(PlanningSupport.calendar.startOfDay(for: shift.start))
                                   }
                               }, refresh: refresh)
        case .edit(let shift, let hours):
            PlanningShiftEditView(shift: shift, defaultDay: shift.start, hours: hours, onSaved: show)
        case .duplicate(let shift):
            PlanningShiftEditView(shift: nil, defaultDay: PlanningSupport.nextDay(shift.start), copying: shift, onSaved: show)
        case .log(let shift, let hours):
            SessionAjoutView(plannedShift: shift, suggestedInterval: hours)
        case .leave(let day):
            CongesEditSheet(entry: nil, defaultDay: day)
        case .editLeave(let id):
            CongesEditSheet(entry: PlanningActions.leave(id, context: context), defaultDay: now)
        case .copy(let start):
            PlanningCopyView(sourceWeekStart: start, onCopied: showWeek)
        case .share(let start):
            PlanningShareSheet(facts: facts, weekStart: start)
        case .clash(let clash):
            PlanningClashSheet(clash: clash, moves: moves(clash),
                               apply: { (move: PlanningMove) in apply(move, to: clash) },
                               edit: { openEdit(clash.shift.id) },
                               swap: swapAction,
                               leave: { route.sheet = .leave(clash.shift.start) },
                               settle: settleAction(clash))
        }
    }

    private var swapAction: (() -> Void)? {
        if !modules.isActive("shift_swaps") { return nil }
        return {
            route.sheet = nil
            route.showsSwaps = true
        }
    }

    private func apply(_ move: PlanningMove, to clash: PlanningClash) {
        route.sheet = nil
        PlanningActions.apply(move, to: clash, context: context, undo: undoCenter)
    }

    private func openEdit(_ id: UUID) {
        let wanted: FetchDescriptor<PlannedShift> = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.uid == id })
        route.sheet = (try? context.fetch(wanted))?.first.map { PlanningSheet.edit($0) }
    }

    private func settleAction(_ clash: PlanningClash) -> (() -> Void)? {
        if !clash.withClass { return nil }
        return {
            route.sheet = nil
            PlanningActions.setSettled(clash, true)
            refresh()
            undoCenter?.register(message: "Conflit réglé") {
                PlanningActions.setSettled(clash, false)
                refresh()
            }
        }
    }
}
