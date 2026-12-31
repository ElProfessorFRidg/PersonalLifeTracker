import SwiftUI
import SwiftData

/// Un créneau touché. À venir : ses heures, et le conflit à régler. Passé : « Fait », aux heures vues ou prévues.
struct PlanningShiftSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(ModuleStore.self) private var modules
    @Query private var allShifts: [PlannedShift]
    @Query private var places: [Place]

    let shift: PlannedShift
    let seen: DateInterval?
    let isWaiting: Bool
    let clash: PlanningClash?
    let moves: [PlanningMove]
    let prep: ShiftPrep
    let apply: (PlanningMove) -> Void
    let open: (PlanningSheet) -> Void
    let swap: (() -> Void)?
    /// Nil quand la feuille s'ouvre déjà depuis ce jour.
    let openDay: (() -> Void)?
    let refresh: () -> Void

    @State private var team: [EchMember] = []
    @State private var start: Date
    @State private var end: Date
    @State private var asksReason: Bool = false
    @State private var picksDay: Bool = false
    @State private var asksDelete: Bool = false
    /// Le créneau vient d'être supprimé : plus rien à relire dessus.
    @State private var isClosed: Bool = false

    init(shift: PlannedShift, seen: DateInterval?, isWaiting: Bool, clash: PlanningClash?, moves: [PlanningMove], prep: ShiftPrep = ShiftPrep(),
         apply: @escaping (PlanningMove) -> Void, open: @escaping (PlanningSheet) -> Void, swap: (() -> Void)?,
         openDay: (() -> Void)? = nil, refresh: @escaping () -> Void) {
        // Le jour se change ici : la marge couvre un déplacement de plusieurs semaines.
        _allShifts = Query(FetchDescriptor<PlannedShift>.since(shift.start.addingTimeInterval(-60 * 86_400)))
        self.shift = shift
        self.seen = seen
        self.isWaiting = isWaiting
        self.clash = clash
        self.moves = moves
        self.prep = prep
        self.apply = apply
        self.open = open
        self.swap = swap
        self.openDay = openDay
        self.refresh = refresh
        var line: PlanningWeekLine = PlanningWeekLine(id: "", activity: shift.activity, start: shift.start, end: shift.end, state: .missed, minutes: 0)
        line.seen = isWaiting ? seen : nil
        let hours: DateInterval = line.doneHours ?? DateInterval(start: shift.start, end: max(shift.start, shift.end))
        _start = State(initialValue: hours.start)
        _end = State(initialValue: hours.end)
    }

    private var calendar: Calendar { return PlanningSupport.calendar }
    private var planned: DateInterval { return DateInterval(start: shift.start, end: max(shift.start, shift.end)) }
    private var hasChanges: Bool { return start != shift.start || end != shift.end }
    /// Dans l'heure, ou déjà commencé.
    private var isSoon: Bool {
        let now: Date = Date()
        return !isWaiting && shift.start.timeIntervalSince(now) < 3600 && shift.end > now
    }
    private var length: String { return PlanningText.hours(max(0, Int(end.timeIntervalSince(start)) / 60)) }

    private var problem: String? {
        switch PlanningRules.validate(start: start, end: end) {
        case .endNotAfterStart: return "La fin doit être après le début"
        case .tooLong: return "Un créneau ne dépasse pas 24 h"
        case .valid: break
        }
        if isWaiting || !hasChanges { return nil }
        let hit: PlanSlot? = PlanningRules.overlapping(start: start, end: end, in: allShifts.map { $0.planSlot }, excluding: shift.uid)
            .first(where: { $0.activity == shift.activity })
        return hit.map { "Déjà \(shift.activity.title.lowercased()) de \(PlanningSupport.range(start: $0.start, end: $0.end))" }
    }

    // MARK: Écran

    var body: some View {
        NavigationStack {
            PLTScreen(title: isWaiting ? "À confirmer" : "Créneau") {
                if !isClosed { content }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                PLTActionBar {
                    Button(isWaiting ? "Fait, \(length)" : "Enregistrer \(length)") { save() }
                        .buttonStyle(.pltPrimary)
                        .disabled(isClosed || problem != nil || (!isWaiting && !hasChanges))
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .confirmationDialog("Pourquoi pas ?", isPresented: $asksReason, titleVisibility: .visible) {
                ForEach(PlanningAbsence.choices(on: shift.start)) { (reason: PlanningAbsence) in
                    Button(reason.rawValue) { answer(reason) }
                }
                Button("Annuler", role: .cancel) { }
            }
            .confirmationDialog("Supprimer ce créneau ?", isPresented: $asksDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    isClosed = true
                    PlanningActions.delete(shift, context: context, undo: undoCenter)
                    dismiss()
                }
                Button("Annuler", role: .cancel) { }
            }
        }
        .onAppear { team = TeamImport.known(modules) }
        .interactiveDismissDisabled(!isClosed && !isWaiting && hasChanges)
    }

    @ViewBuilder
    private var content: some View {
        head
        if let clash = clash {
            PlanningClashCard(clash: clash, moves: moves, apply: apply, openAll: { open(.clash(clash)) })
        }
        if isWaiting, let seen = seen {
            DOFlowLayout {
                hoursPill("Vu", seen)
                hoursPill("Prévu", planned)
            }
        }
        PlanningDayRuler(start: $start, end: $end, activity: shift.activity, shifts: allShifts, excluding: shift.uid,
                         marks: isWaiting ? [planned.start, planned.end] + (seen.map { [$0.start, $0.end] } ?? []) : [], latest: isWaiting ? Date() : nil)
        PlanningTimeTiles(start: $start, end: $end)
        if let problem = problem { PLTBanner(kind: .error, title: problem) }
        // L'équipe suit les heures choisies : décaler le créneau montre qui sera là.
        if shift.activity == .work && end > start { TeamDayCard(team: team, date: start, mine: [ShiftFact(start: start, end: end)]) }
        if !isWaiting && !hasChanges { ShiftPrepGroup(prep: prep, calendar: calendar) }
        PLTListGroup {
            if let openDay = openDay, !hasChanges || isWaiting { PLTRow(symbol: "calendar.day.timeline.left", title: "Voir la journée", action: openDay) }
            if isSoon { ToolRow("delay_log", title: "Je suis en retard") }
            PLTRow(symbol: "calendar.badge.minus", title: isWaiting ? "J'y étais pas" : "J'y serai pas") { asksReason = true }
            PLTRow(symbol: "plus.square.on.square", title: "Dupliquer") { open(.duplicate(shift)) }
            if let swap = swap, !isWaiting { PLTRow(symbol: "arrow.left.arrow.right", title: "Échanger", action: swap) }
            PLTRow(symbol: "slider.horizontal.3", title: "Tout modifier", showsSeparator: false) {
                open(.edit(shift, hours: isWaiting || !hasChanges || end <= start ? nil : DateInterval(start: start, end: end)))
            }
        }
        Button("Supprimer ce créneau", role: .destructive) { asksDelete = true }
            .buttonStyle(.pltText)
            .frame(maxWidth: .infinity)
    }

    private var head: some View {
        let place: String = places.first(where: { $0.uid == shift.placeUID })?.name ?? shift.activity.title
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if isWaiting {
                dayTitle
            } else {
                // Le jour ne s'écrit qu'une fois : le toucher ouvre le calendrier.
                Button { withAnimation(.snappy(duration: 0.25)) { picksDay.toggle() } } label: {
                    HStack(spacing: Theme.Spacing.s) {
                        dayTitle
                        Image(systemName: "chevron.down")
                            .font(.headline)
                            .foregroundStyle(palette.textSecondary)
                            .rotationEffect(.degrees(picksDay ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pltTap)
                .accessibilityHint("Changer le jour")
            }
            Text(shift.note.isEmpty ? place : "\(place), \(shift.note)")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            if picksDay {
                DatePicker("Jour", selection: dayBinding, displayedComponents: [.date])
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .transition(.opacity)
            }
        }
    }

    private var dayTitle: some View {
        Text(DonneesText.capitalized(DonneesText.dayTitle(start, calendar: calendar)))
            .font(.system(.title, design: .rounded).weight(.bold))
            .foregroundStyle(palette.textPrimary)
            .minimumScaleFactor(0.8)
            .multilineTextAlignment(.leading)
            .accessibilityAddTraits(.isHeader)
    }

    private func hoursPill(_ title: String, _ hours: DateInterval) -> some View {
        DOPill(title: "\(title) \(PlanningSupport.range(start: hours.start, end: hours.end))", isOn: start == hours.start && end == hours.end) {
            start = hours.start
            end = hours.end
        }
    }

    /// Changer le jour garde les heures.
    private var dayBinding: Binding<Date> {
        return Binding<Date>(get: { return start }, set: { (picked: Date) in
            let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: picked)).day ?? 0
            start = calendar.date(byAdding: .day, value: days, to: start) ?? start
            end = calendar.date(byAdding: .day, value: days, to: end) ?? end
        })
    }

    // MARK: Actions

    private func save() {
        if problem != nil || isClosed || end <= start { return }
        if !isWaiting {
            isClosed = true
            PlanningActions.update(shift, start: start, end: end, activity: shift.activity, placeUID: shift.placeUID, employerUID: shift.employerUID,
                                   note: shift.note, context: context, undo: undoCenter)
            dismiss()
            return
        }
        // Une autre session est déjà là : on règle ça dans la saisie complète.
        if PlanningActions.logSession(shift, interval: DateInterval(start: start, end: end), context: context, undo: undoCenter) {
            refresh()
            dismiss()
        } else {
            open(.log(shift, hours: DateInterval(start: start, end: end)))
        }
    }

    private func answer(_ reason: PlanningAbsence) {
        isClosed = true
        PlanningActions.markAbsent(shift, reason: reason, context: context, undo: undoCenter)
        refresh()
        dismiss()
    }
}
