import SwiftUI
import SwiftData

/// Feuille d'ajout ou de modification d'un créneau prévu. Une fin avant le début tombe le lendemain.
struct PlanningShiftEditView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \PlannedShift.start) private var allShifts: [PlannedShift]
    @Query(sort: \Place.name) private var places: [Place]
    @Query private var contracts: [Contract]

    private let shift: PlannedShift?
    private let shiftID: UUID?
    /// Créneau à reprendre tel quel, un autre jour.
    private let isCopy: Bool
    /// Début imposé, touché dans la grille : seule la durée vient de l'habitude.
    private let startsAt: Date?
    /// Jour du créneau enregistré, pour que l'écran d'en dessous s'y place.
    private let onSaved: (Date) -> Void
    @State private var start: Date
    @State private var end: Date
    @State private var activity: ActivityType
    @State private var placeID: UUID?
    @State private var note: String
    /// Autres jours de la semaine qui reçoivent le même créneau.
    @State private var otherDays: Set<Date> = []
    @State private var confirmDelete: Bool = false
    @State private var isClosed: Bool = false
    /// Les heures et le lieu proposés ne sont posés qu'une fois : « Aucun » reste un choix possible.
    @State private var isPrefilled: Bool = false

    init(shift: PlannedShift?, defaultDay: Date, copying model: PlannedShift? = nil, startsAt: Date? = nil,
         onSaved: @escaping (Date) -> Void = { _ in }) {
        self.shift = shift
        self.shiftID = shift?.uid
        self.isCopy = shift == nil && model != nil
        self.startsAt = startsAt
        self.onSaved = onSaved
        let cal: Calendar = PlanningSupport.calendar
        if let s = shift {
            _start = State(initialValue: s.start)
            _end = State(initialValue: s.end)
        } else if let m = model {
            let from: Date = PlanningEditRules.at(m.start, on: defaultDay, calendar: cal)
            _start = State(initialValue: from)
            _end = State(initialValue: from.addingTimeInterval(m.end.timeIntervalSince(m.start)))
        } else {
            let hours: DateInterval = PlanningEditRules.suggestedHours(day: defaultDay, slots: [], calendar: cal)
            let from: Date = startsAt ?? hours.start
            _start = State(initialValue: from)
            _end = State(initialValue: from.addingTimeInterval(hours.duration))
        }
        let known: PlannedShift? = shift ?? model
        _activity = State(initialValue: known?.activity ?? ActivityType.work)
        _placeID = State(initialValue: known?.placeUID)
        _note = State(initialValue: known?.note ?? "")
    }

    private var calendar: Calendar { return PlanningSupport.calendar }

    private var validation: ShiftValidation {
        return PlanningRules.validate(start: start, end: end)
    }

    private var overlaps: [PlanSlot] {
        if validation != .valid { return [] }
        return PlanningRules.overlapping(start: start, end: end, in: allShifts.map { $0.planSlot }, excluding: shiftID)
    }

    private var hasNewTimes: Bool {
        if isClosed { return false }
        guard let s = shift else { return true }
        return s.start != start || s.end != end || s.activityRaw != activity.rawValue
    }

    private var hasChanges: Bool {
        if isClosed { return false }
        guard let s = shift else { return !note.isEmpty || !otherDays.isEmpty }
        return hasNewTimes || s.note != note || s.placeUID != placeID
    }

    /// Ce qui empêche d'enregistrer, relu à chaque changement.
    private var issue: String? {
        switch validation {
        case .endNotAfterStart: return "La fin doit être après le début"
        case .tooLong: return "Un créneau ne dépasse pas 24 h"
        case .valid: break
        }
        // Deux fois la même activité au même moment : impossible. Taf contre cours reste un conflit à régler au Planning.
        if hasNewTimes, let hit = overlaps.first(where: { $0.activity == activity }) {
            return "Déjà \(activity.title.lowercased()) de \(PlanningSupport.range(start: hit.start, end: hit.end))"
        }
        return nil
    }

    private var durationText: String {
        return Formatting.duration(minutes: Int(end.timeIntervalSince(start)) / 60)
    }

    private var endsNextDay: Bool { return !calendar.isDate(start, inSameDayAs: end) }

    /// Le même créneau, décalé sur un autre jour.
    private func hours(on day: Date) -> DateInterval {
        let from: Date = PlanningEditRules.at(start, on: day, calendar: calendar)
        return DateInterval(start: from, end: PlanningEditRules.end(start: from, time: end, calendar: calendar))
    }

    /// Les autres jours de la semaine où ces heures sont libres.
    private var freeDays: [Date] {
        if validation != .valid { return [] }
        let week: Date = PlanningRules.weekStart(for: start, calendar: calendar)
        let slots: [PlanSlot] = allShifts.map { $0.planSlot }
        return PlanningRules.days(ofWeekStarting: week, calendar: calendar).filter { (day: Date) -> Bool in
            if calendar.isDate(day, inSameDayAs: start) { return false }
            let wanted: DateInterval = hours(on: day)
            return !PlanningRules.overlapping(start: wanted.start, end: wanted.end, in: slots, excluding: nil)
                .contains(where: { $0.activity == activity })
        }
    }

    private var chosenDays: [Date] {
        return freeDays.filter { otherDays.contains($0) }
    }

    private var actionTitle: String {
        if shift != nil { return "Enregistrer \(durationText)" }
        let extra: Int = chosenDays.count
        return extra == 0 ? "Ajouter \(durationText)" : "Ajouter \(extra + 1) créneaux"
    }

    // MARK: Liaisons

    /// Changer le jour garde les heures.
    private var dayBinding: Binding<Date> {
        return Binding<Date>(get: { return start }, set: { (picked: Date) in
            let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: picked)).day ?? 0
            start = calendar.date(byAdding: .day, value: days, to: start) ?? start
            end = calendar.date(byAdding: .day, value: days, to: end) ?? end
        })
    }

    /// Changer le début garde la durée.
    private var startBinding: Binding<Date> {
        return Binding<Date>(get: { return start }, set: { (picked: Date) in
            let length: TimeInterval = end.timeIntervalSince(start)
            start = picked
            end = picked.addingTimeInterval(length)
        })
    }

    private var endBinding: Binding<Date> {
        return Binding<Date>(get: { return end }, set: { (picked: Date) in
            end = PlanningEditRules.end(start: start, time: picked, calendar: calendar)
        })
    }

    // MARK: Écran

    var body: some View {
        NavigationStack {
            PLTScreen(title: shift == nil ? "Nouveau créneau" : "Modifier le créneau") {
                dayRow
                times
                message
                if shift == nil { daysRow }
                details
                if shift != nil {
                    Button("Supprimer ce créneau", role: .destructive) { confirmDelete = true }
                        .buttonStyle(.pltText)
                        .frame(maxWidth: .infinity)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                PLTActionBar {
                    Button(actionTitle) { save() }
                        .buttonStyle(.pltPrimary)
                        .disabled(issue != nil)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .confirmationDialog("Supprimer ce créneau ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) { delete() }
                Button("Annuler", role: .cancel) { }
            }
            .onChange(of: activity) { (_: ActivityType, picked: ActivityType) in
                // Le lieu de taf proposé ne suit pas une autre activité.
                if shift == nil && picked != .work && places.first(where: { $0.uid == placeID })?.type == .taf { placeID = nil }
            }
            .onAppear { prefill() }
        }
        .interactiveDismissDisabled(hasChanges)
    }

    private var dayRow: some View {
        HStack(spacing: Theme.Spacing.s) {
            Text(DonneesText.capitalized(DonneesText.dayTitle(start, calendar: calendar)))
                .font(.system(.title, design: .rounded).weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .minimumScaleFactor(0.8)
            Spacer(minLength: Theme.Spacing.s)
            DatePicker("Jour", selection: dayBinding, displayedComponents: [.date])
                .labelsHidden()
        }
    }

    private var times: some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
        return layout {
            timeTile("Début", selection: startBinding)
            timeTile(endsNextDay ? "Fin, le lendemain" : "Fin", selection: endBinding)
        }
    }

    private func timeTile(_ title: String, selection: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .accessibilityHidden(true)
            DatePicker(title, selection: selection, displayedComponents: [.hourAndMinute])
                .labelsHidden()
                .scaleEffect(1.2, anchor: .leading)
                .frame(minHeight: 48)
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
    }

    @ViewBuilder
    private var message: some View {
        if let issue = issue {
            PLTBanner(kind: .error, title: issue)
        } else if let other = overlaps.first(where: { $0.activity != activity }) {
            PLTBanner(kind: .warning, title: "En même temps que \(other.activity.title.lowercased()), \(PlanningSupport.range(start: other.start, end: other.end))")
        }
    }

    @ViewBuilder
    private var daysRow: some View {
        let days: [Date] = freeDays
        if !days.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Aussi le")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                DOFlowLayout {
                    ForEach(days, id: \.self) { (day: Date) in
                        DOPill(title: PlanningSupport.dayShort(day), isOn: otherDays.contains(day)) { toggle(day) }
                    }
                }
            }
        }
    }

    private func toggle(_ day: Date) {
        if otherDays.contains(day) { otherDays.remove(day) } else { otherDays.insert(day) }
    }

    private var details: some View {
        PLTCard {
            PLTPickerRow("Activité", selection: $activity) {
                ForEach(ActivityType.allCases) { (a: ActivityType) in
                    Text(a.title).tag(a)
                }
            }
            if !PlanningRules.countedActivities.contains(activity) {
                DOMention(text: "Pas compté dans prévu et fait.")
            }
            if !places.isEmpty {
                PLTPickerRow("Lieu", selection: $placeID) {
                    Text("Aucun").tag(Optional<UUID>.none)
                    ForEach(places) { (p: Place) in
                        Text(p.name).tag(Optional<UUID>(p.uid))
                    }
                }
            }
            PLTTextField("Note, facultatif", text: $note)
                .textFieldStyle(.plt)
                .submitLabel(.done)
        }
    }

    // MARK: Actions

    /// Nouveau créneau : les heures habituelles de ce jour-là, et le lieu du dernier taf ou le seul lieu de taf.
    private func prefill() {
        if isPrefilled || shift != nil || isCopy { return }
        isPrefilled = true
        let hours: DateInterval = PlanningEditRules.suggestedHours(day: start, slots: allShifts.map { $0.planSlot }, calendar: calendar)
        start = startsAt ?? hours.start
        end = start.addingTimeInterval(hours.duration)
        let last: UUID? = allShifts.last(where: { $0.activity == .work && $0.placeUID != nil })?.placeUID
        let taf: [Place] = places.filter { $0.type == .taf }
        if let last = last, places.contains(where: { $0.uid == last }) {
            placeID = last
        } else if taf.count == 1 {
            placeID = taf[0].uid
        }
    }

    /// Employeur du lieu choisi, pour que la paie prévue aille au bon contrat.
    private var employerUID: UUID? {
        if activity != .work { return nil }
        guard let place = placeID else { return shift?.employerUID }
        let day: Date = calendar.startOfDay(for: start)
        let owner: Contract? = contracts.first(where: { (c: Contract) -> Bool in
            c.placeUIDs.contains(place) && c.startDate <= end && (c.endDate ?? Date.distantFuture) >= day
        })
        return owner?.employer?.uid ?? shift?.employerUID
    }

    private func save() {
        if issue != nil || isClosed { return }
        let employer: UUID? = employerUID
        let days: [Date] = chosenDays
        isClosed = true
        if let s = shift {
            PlanningActions.update(s, start: start, end: end, activity: activity, placeUID: placeID, employerUID: employer, note: note,
                                   context: context, undo: undoCenter)
        } else {
            let all: [DateInterval] = [DateInterval(start: start, end: end)] + days.map { hours(on: $0) }
            let created: [PlannedShift] = all.map { (h: DateInterval) -> PlannedShift in
                PlannedShift(start: h.start, end: h.end, activity: activity, placeUID: placeID, employerUID: employer, note: note)
            }
            PlanningActions.add(created, message: created.count == 1 ? "Créneau ajouté" : "\(created.count) créneaux ajoutés",
                                context: context, undo: undoCenter)
        }
        onSaved(start)
        dismiss()
    }

    private func delete() {
        if let s = shift {
            isClosed = true
            PlanningActions.delete(s, context: context, undo: undoCenter)
        }
        dismiss()
    }
}
