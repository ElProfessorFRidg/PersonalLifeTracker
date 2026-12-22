import SwiftUI
import SwiftData

/// Feuille d'ajout ou de modification d'un créneau prévu. Passer minuit est permis.
struct PlanningShiftEditView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \PlannedShift.start) private var allShifts: [PlannedShift]
    @Query(sort: \Place.name) private var places: [Place]

    private let shift: PlannedShift?
    private let shiftID: UUID?
    @State private var start: Date
    @State private var end: Date
    @State private var activity: ActivityType
    @State private var placeID: UUID?
    @State private var note: String
    @State private var confirmDelete: Bool = false
    @State private var isDeleted: Bool = false
    /// Le lieu proposé n'est posé qu'une fois : « Aucun » reste un choix possible.
    @State private var suggestedPlace: Bool = false

    init(shift: PlannedShift?, defaultDay: Date) {
        self.shift = shift
        self.shiftID = shift?.uid
        if let s = shift {
            _start = State(initialValue: s.start)
            _end = State(initialValue: s.end)
            _activity = State(initialValue: s.activity)
            _placeID = State(initialValue: s.placeUID)
            _note = State(initialValue: s.note)
        } else {
            let cal: Calendar = PlanningSupport.calendar
            let base: Date = cal.date(bySettingHour: 9, minute: 0, second: 0, of: defaultDay) ?? defaultDay
            _start = State(initialValue: base)
            _end = State(initialValue: base.addingTimeInterval(4 * 3600))
            _activity = State(initialValue: ActivityType.work)
            _placeID = State(initialValue: nil)
            _note = State(initialValue: "")
        }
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
        if isDeleted { return false }
        guard let s = shift else { return true }
        return s.start != start || s.end != end || s.activityRaw != activity.rawValue
    }

    private var hasChanges: Bool {
        if isDeleted { return false }
        guard let s = shift else { return !note.isEmpty }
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

    // MARK: Liaisons

    /// Changer le jour garde les heures.
    private var dayBinding: Binding<Date> {
        return Binding<Date>(get: { return start }, set: { (picked: Date) in
            let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: picked)).day ?? 0
            start = calendar.date(byAdding: .day, value: days, to: start) ?? start
        })
    }

    private var endsNextDay: Binding<Bool> {
        return Binding<Bool>(
            get: { return !calendar.isDate(start, inSameDayAs: end) },
            set: { (isNext: Bool) in end = calendar.date(byAdding: .day, value: isNext ? 1 : -1, to: end) ?? end }
        )
    }

    // MARK: Écran

    var body: some View {
        NavigationStack {
            PLTScreen(title: shift == nil ? "Nouveau créneau" : "Modifier le créneau") {
                dayRow
                times
                message
                details
                if shift != nil {
                    Button("Supprimer ce créneau", role: .destructive) { confirmDelete = true }
                        .buttonStyle(.pltText)
                        .frame(maxWidth: .infinity)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                PLTActionBar {
                    Button(shift == nil ? "Ajouter \(durationText)" : "Enregistrer \(durationText)") { save() }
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
            .onChange(of: start) { (oldValue: Date, newValue: Date) in
                end = end.addingTimeInterval(newValue.timeIntervalSince(oldValue))
            }
            .onChange(of: activity) { (_: ActivityType, picked: ActivityType) in
                // Le lieu de taf proposé ne suit pas une autre activité.
                if shift == nil && picked != .work && places.first(where: { $0.uid == placeID })?.type == .taf { placeID = nil }
            }
            .onAppear { suggestPlace() }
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
        return VStack(spacing: Theme.Spacing.s) {
            layout {
                timeTile("Début", selection: $start)
                timeTile("Fin", selection: $end)
            }
            Toggle("Finit le lendemain", isOn: endsNextDay)
                .padding(.horizontal, Theme.Spacing.m)
                .frame(minHeight: 48)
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
        }
    }

    // MARK: Actions

    /// Un seul lieu de taf connu : il est proposé pour un nouveau créneau.
    private func suggestPlace() {
        if suggestedPlace || shift != nil { return }
        suggestedPlace = true
        let taf: [Place] = places.filter { $0.type == .taf }
        if taf.count == 1 { placeID = taf[0].uid }
    }

    private func save() {
        if issue != nil { return }
        if let s = shift {
            s.start = start
            s.end = end
            s.activityRaw = activity.rawValue
            s.placeUID = placeID
            s.note = note
        } else {
            context.insert(PlannedShift(start: start, end: end, activity: activity, placeUID: placeID, note: note))
        }
        context.saveOrReport()
        dismiss()
    }

    private func delete() {
        if let s = shift {
            isDeleted = true
            PlanningActions.delete(s, context: context, undo: undoCenter)
        }
        dismiss()
    }
}
