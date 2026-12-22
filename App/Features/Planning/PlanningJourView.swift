import SwiftUI
import SwiftData

/// Détail d'un jour : total fait contre prévu, rubans, créneaux et congé, conflit à régler.
struct PlanningJourView: View {
    @Environment(ModuleStore.self) private var modules
    @State private var day: Date
    @State private var now: Date = Date()

    init(day: Date) {
        _day = State(initialValue: PlanningSupport.calendar.startOfDay(for: day))
    }

    var body: some View {
        let calendar: Calendar = PlanningSupport.calendar
        return FactsReader { (facts: AppFacts) in
            PlanningDayScreen(data: PlanningWeekData(facts: facts, weekStart: PlanningRules.weekStart(for: day, calendar: calendar),
                                                     active: ecoleActiveIDs(modules), now: max(now, Date()), calendar: calendar),
                              day: $day, refresh: { now = Date() })
        }
    }
}

private struct PlanningDayScreen: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \PlannedShift.start) private var shifts: [PlannedShift]
    @Query(sort: \WorkSession.startDate) private var sessions: [WorkSession]

    let data: PlanningWeekData
    @Binding var day: Date
    let refresh: () -> Void

    @State private var sheet: PlanningSheet? = nil
    @State private var deleted: PlannedShift? = nil
    @State private var deletedLeave: LeaveFact? = nil
    @State private var showsSwaps: Bool = false

    private var calendar: Calendar { return PlanningSupport.calendar }

    private var done: Int {
        return (data.totals.days.first(where: { calendar.isDate($0.day, inSameDayAs: day) })?.totalSeconds ?? 0) / 60
    }

    private var planned: Int {
        let slots: [PlanSlot] = data.busy.map { PlanSlot(id: $0.shiftID ?? UUID(), start: $0.start, end: $0.end, activity: $0.activity) }
        return PlanningRules.plannedMinutes(day: day, slots: slots, calendar: calendar)
    }

    var body: some View {
        let clash: PlanningClash? = data.clash(on: day)
        return PLTHeroScreen(title: "Jour") {
            hero
        } content: {
            ribbons
            PlanningDayCard(day: day, data: data, shifts: shifts, sessions: sessions,
                            actions: PlanningDayActions(
                                edit: { (shift: PlannedShift) in sheet = .edit(shift) },
                                delete: { (shift: PlannedShift) in deleted = shift },
                                leave: { sheet = .leave(day) },
                                swap: swapAction,
                                deleteLeave: { (leave: LeaveFact) in deletedLeave = leave }))
            if let clash = clash {
                PlanningClashCard(clash: clash, moves: data.moves(for: clash),
                                  apply: { (move: PlanningMove) in apply(move, to: clash) },
                                  openAll: { sheet = .clash(clash) })
            }
        } bar: {
            if clash == nil {
                Button("Ajouter un créneau") { sheet = .add(day) }.buttonStyle(.pltPrimary)
            } else {
                Button("Ajouter un créneau") { sheet = .add(day) }.buttonStyle(.pltSecondary)
            }
        }
        .sheet(item: $sheet) { (item: PlanningSheet) in
            sheetContent(item)
        }
        .confirmationDialog("Supprimer ce créneau ?", isPresented: Binding<Bool>(
            get: { return deleted != nil },
            set: { (shown: Bool) in if !shown { deleted = nil } }
        ), titleVisibility: .visible, presenting: deleted) { (shift: PlannedShift) in
            Button("Supprimer", role: .destructive) { PlanningActions.delete(shift, context: context, undo: undoCenter) }
            Button("Annuler", role: .cancel) { }
        }
        .confirmationDialog("Supprimer ce congé ?", isPresented: Binding<Bool>(
            get: { return deletedLeave != nil },
            set: { (shown: Bool) in if !shown { deletedLeave = nil } }
        ), titleVisibility: .visible, presenting: deletedLeave) { (leave: LeaveFact) in
            Button("Supprimer", role: .destructive) { PlanningActions.deleteLeave(leave.id, context: context, undo: undoCenter) }
            Button("Annuler", role: .cancel) { }
        }
        .navigationDestination(isPresented: $showsSwaps) { EchSwapView() }
    }

    // MARK: Tête

    private var hero: some View {
        let isDone: Bool = done > 0 || day < calendar.startOfDay(for: data.now)
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.s) {
                Text(DonneesText.capitalized(DonneesText.dayTitle(day, calendar: calendar)))
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(palette.heroOn)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Spacing.s)
                arrow("chevron.left", label: "Jour précédent", by: -1)
                arrow("chevron.right", label: "Jour suivant", by: 1)
            }
            if isDone {
                PLTHeroFigure(Formatting.duration(minutes: done), suffix: "/ \(Formatting.duration(minutes: planned)) prévu")
                PLTHeroCaption(PlanningSupport.differenceText(minutes: done - planned))
            } else {
                PLTHeroFigure(Formatting.duration(minutes: planned), suffix: "prévu")
            }
        }
    }

    private func arrow(_ symbol: String, label: String, by delta: Int) -> some View {
        Button(action: { day = calendar.date(byAdding: .day, value: delta, to: day) ?? day }) {
            PLTHeroIcon(systemName: symbol)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: Rubans

    private var ribbons: some View {
        let plannedInputs: [DayTimelineInput] = data.busy.map { (b: PlanningBusy) -> DayTimelineInput in
            DayTimelineInput(start: b.start, end: b.end, activity: b.activity, isDoubt: false)
        }
        let plannedSegments: [DaySegment] = DayTimeline.segments(day: day, inputs: plannedInputs, now: data.now, calendar: calendar)
        let realSegments: [DaySegment] = DayTimeline.segments(day: day, inputs: sessions.map { $0.timelineInput }, now: data.now, calendar: calendar)
        let range: HourRange = DayTimeline.visibleRange(segments: plannedSegments + realSegments)
        let nowHour: Double? = DayTimeline.nowHour(day: day, now: data.now, calendar: calendar)
        return PLTCard {
            Text("Prévu")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            HourRibbon(segments: plannedSegments, range: range, nowHour: nowHour,
                       summary: "Prévu. " + DayTimeline.summary(segments: plannedSegments))
            Text("Réel")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .padding(.top, Theme.Spacing.xs)
            HourRibbon(segments: realSegments, range: range, nowHour: nowHour,
                       summary: "Réel. " + DayTimeline.summary(segments: realSegments))
        }
    }

    // MARK: Actions

    private var swapAction: (() -> Void)? {
        if !modules.isActive("shift_swaps") { return nil }
        return {
            sheet = nil
            showsSwaps = true
        }
    }

    private func apply(_ move: PlanningMove, to clash: PlanningClash) {
        sheet = nil
        PlanningActions.move(clash.shift.id, start: move.start, end: move.end,
                             message: "Taf de \(Formatting.clock(move.start, calendar: calendar)) à \(Formatting.clock(move.end, calendar: calendar))",
                             context: context, undo: undoCenter)
    }

    private func settleAction(_ clash: PlanningClash) -> (() -> Void)? {
        if !clash.withClass { return nil }
        return {
            sheet = nil
            PlanningActions.setSettled(clash, true)
            refresh()
            undoCenter?.register(message: "Conflit réglé") {
                PlanningActions.setSettled(clash, false)
                refresh()
            }
        }
    }

    private func openEdit(_ id: UUID) {
        if let shift = shifts.first(where: { $0.uid == id }) {
            sheet = .edit(shift)
        } else {
            sheet = nil
        }
    }

    @ViewBuilder
    private func sheetContent(_ item: PlanningSheet) -> some View {
        switch item {
        case .add(let date):
            PlanningShiftEditView(shift: nil, defaultDay: date)
        case .edit(let shift):
            PlanningShiftEditView(shift: shift, defaultDay: shift.start)
        case .leave(let date):
            PlanningLeaveView(defaultDay: date)
        case .copy(let start):
            PlanningCopyView(sourceWeekStart: start)
        case .clash(let clash):
            PlanningClashSheet(clash: clash, moves: data.moves(for: clash),
                               apply: { (move: PlanningMove) in apply(move, to: clash) },
                               edit: { openEdit(clash.shift.id) },
                               swap: swapAction,
                               leave: { sheet = .leave(clash.shift.start) },
                               settle: settleAction(clash))
        }
    }
}
