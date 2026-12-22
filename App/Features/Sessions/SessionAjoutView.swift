import SwiftUI
import SwiftData

/// Écran `session-ajout` : saisie d'une session passée. Présenté en feuille : il porte sa propre NavigationStack.
struct SessionAjoutView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Query(sort: \Place.name) private var places: [Place]
    @Query private var allSessions: [WorkSession]

    @State private var selectedPlaceID: UUID? = nil
    @State private var activity: ActivityType = .work
    @State private var day: Date
    @State private var startTime: Date
    @State private var endTime: Date
    @State private var endsNextDay: Bool
    @State private var saveFailed: Bool = false
    @State private var hasPrefilled: Bool = false

    private let source: SessionSource
    private let suggestedInterval: DateInterval?

    init(plannedShift: PlannedShift? = nil, suggestedInterval: DateInterval? = nil) {
        source = plannedShift == nil ? .manual : .planning
        self.suggestedInterval = suggestedInterval
        let calendar = Calendar.current
        let now = Date()
        let defaultEnd = suggestedInterval?.end ?? plannedShift?.end ?? calendar.dateInterval(of: .minute, for: now)?.start ?? now
        let defaultStart = suggestedInterval?.start ?? plannedShift?.start ?? defaultEnd.addingTimeInterval(-3600)
        _selectedPlaceID = State(initialValue: plannedShift?.placeUID)
        _activity = State(initialValue: plannedShift?.activity ?? .work)
        _day = State(initialValue: calendar.startOfDay(for: defaultStart))
        _startTime = State(initialValue: defaultStart)
        _endTime = State(initialValue: defaultEnd)
        _endsNextDay = State(initialValue: !calendar.isDate(defaultStart, inSameDayAs: defaultEnd))
    }

    // MARK: Valeurs calculées

    private var calendar: Calendar { return Calendar.current }

    private var startDate: Date {
        if let suggestedInterval, startTime == suggestedInterval.start,
           calendar.isDate(day, inSameDayAs: suggestedInterval.start) {
            return suggestedInterval.start
        }
        return SessionRules.combine(day: day, time: startTime, calendar: calendar)
    }

    private var endDate: Date {
        if let suggestedInterval, endTime == suggestedInterval.end,
           calendar.isDate(day, inSameDayAs: suggestedInterval.start),
           endsNextDay == !calendar.isDate(suggestedInterval.start, inSameDayAs: suggestedInterval.end) {
            return suggestedInterval.end
        }
        return SessionRules.combine(day: day, time: endTime, dayOffset: endsNextDay ? 1 : 0, calendar: calendar)
    }

    private var errors: [SessionValidationError] {
        let now = Date()
        return SessionRules.validate(start: startDate, end: endDate, now: now, others: otherSessions(now: now))
    }

    private func otherSessions(now: Date) -> [SessionInterval] {
        return allSessions.compactMap { (s: WorkSession) -> SessionInterval? in
            let end: Date = s.endDate ?? now
            return end > s.startDate ? SessionInterval(start: s.startDate, end: end) : nil
        }
    }

    /// Sans horaire proposé : le dernier trou libre, et le lieu de taf s'il n'y en a qu'un.
    private func prefill() {
        if hasPrefilled { return }
        hasPrefilled = true
        guard suggestedInterval == nil, source == .manual else { return }
        let slot: SessionInterval = SessionRules.lastFreeSlot(before: endTime, duration: 3600, others: otherSessions(now: Date()))
        day = calendar.startOfDay(for: slot.start)
        startTime = slot.start
        endTime = slot.end
        endsNextDay = !calendar.isDate(slot.start, inSameDayAs: slot.end)
        let workPlaces: [Place] = places.filter { (p: Place) -> Bool in p.type == .taf }
        if workPlaces.count == 1 { selectedPlaceID = workPlaces.first?.uid }
    }

    private var selectedPlace: Place? {
        guard let id = selectedPlaceID else { return nil }
        return places.first(where: { (p: Place) -> Bool in p.uid == id })
    }

    // MARK: Vue

    var body: some View {
        let currentErrors: [SessionValidationError] = errors
        return NavigationStack {
            PLTHeroScreen(title: "Session passée", tone: activity.tone) {
                PLTHeroFigure(durationText)
                PLTHeroCaption(selectedPlace?.name ?? activity.title)
            } content: {
                if !currentErrors.isEmpty {
                    PLTBanner(kind: .error,
                              title: currentErrors.map { (e: SessionValidationError) -> String in e.message }.joined(separator: " "))
                }
                if saveFailed {
                    PLTBanner(kind: .error,
                              title: "Session pas enregistrée",
                              message: "Réessaie.")
                }
                whenSection
                placeSection
            } bar: {
                Button("Enregistrer la session") { save() }
                    .buttonStyle(.pltPrimary)
                    .disabled(!currentErrors.isEmpty)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .onAppear { prefill() }
        }
    }

    private var placeSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Lieu")
            PLTListGroup {
                PLTRadioRow(symbol: "mappin.slash",
                            tone: .neutral,
                            title: "Aucun lieu",
                            selected: selectedPlaceID == nil,
                            showsSeparator: !places.isEmpty,
                            action: { selectedPlaceID = nil })
                ForEach(places) { (place: Place) in
                    PLTRadioRow(symbol: place.type.symbolName,
                                tone: place.type.tone,
                                title: place.name,
                                selected: selectedPlaceID == place.uid,
                                showsSeparator: place.id != places.last?.id,
                                action: {
                                    selectedPlaceID = place.uid
                                    activity = place.type.defaultActivity
                                })
                }
            }
            activitySection
        }
    }

    private var typeChoices: [ActivityType] {
        let list: [ActivityType] = [.work, .education, .shopping]
        return list
    }

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Type")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
                .padding(.top, Theme.Spacing.xs)
            Picker("Type", selection: $activity) {
                ForEach(typeChoices) { (type: ActivityType) in
                    Text(type.title).tag(type)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            if activity == .shopping {
                DOMention(text: "Les courses ne comptent pas dans tes heures.")
            }
        }
    }

    private var durationText: String {
        let seconds: Int = Int(endDate.timeIntervalSince(startDate))
        if seconds <= 0 { return "0 h" }
        return Formatting.duration(seconds: seconds)
    }

    private var whenSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Quand")
            PLTCard {
                DatePicker("Date", selection: $day, in: ...Date(), displayedComponents: [.date])
                    .frame(minHeight: 44)
                DatePicker("Début", selection: $startTime, displayedComponents: [.hourAndMinute])
                    .frame(minHeight: 44)
                DatePicker("Fin", selection: $endTime, displayedComponents: [.hourAndMinute])
                    .frame(minHeight: 44)
                Toggle("Ça finit le lendemain", isOn: $endsNextDay)
                    .frame(minHeight: 44)
            }
        }
    }

    // MARK: Enregistrement

    private func save() {
        if !errors.isEmpty { return }
        let session = WorkSession(activity: activity,
                                  start: startDate,
                                  end: endDate,
                                  place: selectedPlace,
                                  source: source,
                                  isConfirmed: source == .manual,
                                  note: "")
        context.insert(session)
        do {
            try context.save()
            dismiss()
        } catch {
            context.delete(session)
            saveFailed = true
        }
    }
}
