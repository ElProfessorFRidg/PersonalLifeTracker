import SwiftUI
import SwiftData

/// Écran `session-ajout` : saisie d'une session passée. Présenté en feuille : il porte sa propre NavigationStack.
/// Ouvert sur ce qui est le plus probable : le créneau proposé, la session copiée, le dernier créneau prévu oublié,
/// sinon le dernier trou libre avec le lieu de la dernière saisie.
struct SessionAjoutView: View {
    var plannedShift: PlannedShift? = nil
    var suggestedInterval: DateInterval? = nil
    var copying: WorkSession? = nil

    var body: some View {
        FactsReader { (facts: AppFacts) in
            SessionAjoutForm(facts: facts, plannedShift: plannedShift, suggestedInterval: suggestedInterval, copying: copying)
        }
    }
}

private struct SessionAjoutForm: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Query(sort: \Place.name) private var places: [Place]
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    let facts: AppFacts

    @State private var selectedPlaceID: UUID? = nil
    @State private var activity: ActivityType = .work
    @State private var day: Date
    @State private var startTime: Date
    @State private var endTime: Date
    @State private var saveFailed: Bool = false
    @State private var isSaved: Bool = false
    @State private var hasPrefilled: Bool = false

    private let source: SessionSource
    private let suggestedInterval: DateInterval?
    private let copied: WorkSession?

    init(facts: AppFacts, plannedShift: PlannedShift?, suggestedInterval: DateInterval?, copying copied: WorkSession?) {
        self.facts = facts
        source = plannedShift == nil ? .manual : .planning
        self.suggestedInterval = suggestedInterval
        self.copied = copied
        let calendar = Calendar.current
        let now = Date()
        let defaultEnd = suggestedInterval?.end ?? plannedShift?.end ?? calendar.dateInterval(of: .minute, for: now)?.start ?? now
        let defaultStart = suggestedInterval?.start ?? plannedShift?.start ?? defaultEnd.addingTimeInterval(-3600)
        _selectedPlaceID = State(initialValue: plannedShift?.placeUID)
        _activity = State(initialValue: plannedShift?.activity ?? .work)
        _day = State(initialValue: calendar.startOfDay(for: defaultStart))
        _startTime = State(initialValue: defaultStart)
        _endTime = State(initialValue: defaultEnd)
    }

    // MARK: Valeurs calculées

    private var calendar: Calendar { return Calendar.current }

    /// Une fin plus tôt que le début tombe le lendemain : rien à cocher.
    private var endsNextDay: Bool {
        return SessionRules.endsNextDay(startTime: startTime, endTime: endTime, calendar: calendar)
    }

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

    private var overlapping: WorkSession? {
        let now: Date = Date()
        guard let id = facts.sessions.last(where: { $0.start < endDate && ($0.end ?? now) > startDate })?.id else { return nil }
        return (try? context.fetch(FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.uid == id })))?.first
    }

    private func otherSessions(now: Date) -> [SessionInterval] {
        return facts.sessions.compactMap { (s: SessionFact) -> SessionInterval? in
            let end: Date = s.end ?? now
            return end > s.start ? SessionInterval(start: s.start, end: end) : nil
        }
    }

    private func prefill() {
        if hasPrefilled { return }
        hasPrefilled = true
        let now: Date = Date()
        let others: [SessionInterval] = otherSessions(now: now)
        if let session = copied {
            if let slot = SessionDuplication.suggestion(start: session.startDate, end: session.endDate, now: now, others: others,
                                                        calendar: calendar) {
                show(start: slot.start, end: slot.end)
            }
            activity = session.activity
            selectedPlaceID = session.place?.uid
            return
        }
        guard suggestedInterval == nil, source == .manual else {
            if selectedPlaceID == nil { selectedPlaceID = usualPlace(for: activity) }
            return
        }
        let off: [DateInterval] = facts.leaves.compactMap { (leave: LeaveFact) -> DateInterval? in
            let first: Date = calendar.startOfDay(for: leave.startDay)
            guard let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: leave.endDay)), end > first else { return nil }
            return DateInterval(start: first, end: end)
        }
        if let shift = SessionRules.forgottenShift(shifts: facts.shifts, others: others, leaveDays: off, now: now) {
            show(start: shift.start, end: shift.end)
            activity = shift.activity
            selectedPlaceID = places.contains(where: { $0.uid == shift.placeID }) ? shift.placeID : usualPlace(for: shift.activity)
            return
        }
        // Service en cours pas pointé : parti plus tôt, il va de son début à maintenant.
        if let shift = HoursWaiting.unclocked(facts: facts, now: now, calendar: calendar), endTime.timeIntervalSince(shift.start) >= 900 {
            show(start: shift.start, end: endTime)
            activity = shift.activity
            selectedPlaceID = places.contains(where: { $0.uid == shift.placeID }) ? shift.placeID : usualPlace(for: shift.activity)
            return
        }
        if let last = lastAdded, last.activity == .work || last.activity == .education {
            activity = last.activity
        }
        selectedPlaceID = usualPlace(for: activity)
        let slot: SessionInterval = proposals(now: now).first
            ?? PastSlots.latest(activity: activity, placeID: selectedPlaceID, sessions: seen, leaveDays: off, others: others, now: now, calendar: calendar)
            ?? SessionRules.lastFreeSlot(before: endTime, duration: 3600, others: others)
        show(start: slot.start, end: slot.end)
    }

    /// La dernière saisie, pas la plus récente : on enchaîne souvent plusieurs jours du même type.
    private var lastAdded: WorkSession? {
        var query: FetchDescriptor<WorkSession> = FetchDescriptor<WorkSession>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        query.fetchLimit = 1
        return (try? context.fetch(query))?.first
    }

    /// Le planning de ce jour, puis tes horaires habituels à ce lieu.
    private func proposals(now: Date) -> [SessionInterval] {
        return PastSlots.propose(day: day, activity: activity, placeID: selectedPlaceID, planned: facts.shifts, sessions: seen,
                                 others: otherSessions(now: now), now: now, calendar: calendar)
    }

    private var seen: [PastSlots.Seen] {
        return facts.sessions.compactMap { (s: SessionFact) -> PastSlots.Seen? in
            guard let end = s.end else { return nil }
            return PastSlots.Seen(start: s.start, end: end, activity: s.activity, placeID: s.placeID)
        }
    }

    /// Les autres sessions de ce jour, à leur place sur la règle.
    private var dayOthers: [PLTDayRuler.Other] {
        let span: DateInterval = DateInterval(start: calendar.startOfDay(for: day), duration: 30 * 3600)
        return facts.sessions(in: span, now: Date()).compactMap { (s: SessionFact) -> PLTDayRuler.Other? in
            let end: Date = s.end ?? Date()
            return end > s.start ? PLTDayRuler.Other(interval: DateInterval(start: s.start, end: end), tone: s.activity.tone) : nil
        }
    }

    /// Le prévu attire aussi : un doigt qui passe à côté s'y cale.
    private var dayMarks: [Date] {
        return facts.shifts.filter { $0.activity == activity && calendar.isDate($0.start, inSameDayAs: day) }.flatMap { [$0.start, $0.end] }
    }

    private func show(start: Date, end: Date) {
        day = calendar.startOfDay(for: start)
        startTime = start
        endTime = end
    }

    /// Le lieu de la dernière session de ce type, sinon le seul possible.
    private func usualPlace(for activity: ActivityType) -> UUID? {
        let last: SessionFact? = facts.sessions.last { (s: SessionFact) -> Bool in s.activity == activity && s.placeID != nil }
        let candidates: [Place] = places.filter { (p: Place) -> Bool in
            StartRules.accepts(type: p.type, alsoWorksHere: p.alsoWorksHere, activity: activity)
        }
        return StartRules.place(last: last?.placeID, candidates: candidates.map { $0.uid })
    }

    private var selectedPlace: Place? {
        guard let id = selectedPlaceID else { return nil }
        return places.first(where: { (p: Place) -> Bool in p.uid == id })
    }

    // MARK: Vue

    var body: some View {
        // Une fois enregistrée, la session se chevaucherait elle-même le temps de la fermeture.
        let currentErrors: [SessionValidationError] = isSaved ? [] : errors
        return NavigationStack {
            PLTHeroScreen(title: "Session passée", tone: activity.tone) {
                PLTHeroFigure(durationText)
                PLTHeroCaption(selectedPlace?.name ?? activity.title)
            } content: {
                if !currentErrors.isEmpty {
                    PLTBanner(kind: .error,
                              title: currentErrors.map { (e: SessionValidationError) -> String in e.message }.joined(separator: " "))
                    if currentErrors.contains(.overlap), let other = overlapping {
                        NavigationLink {
                            SessionDetailView(session: other)
                        } label: {
                            Text("Voir l'autre session")
                        }
                        .buttonStyle(.pltSecondary)
                    }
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
                ForEach(places) { (place: Place) in
                    PLTRadioRow(symbol: place.type.symbolName,
                                tone: place.type.tone,
                                title: place.name,
                                selected: selectedPlaceID == place.uid,
                                action: {
                                    selectedPlaceID = place.uid
                                    if !StartRules.accepts(type: place.type, alsoWorksHere: place.alsoWorksHere, activity: activity) {
                                        activity = place.type.defaultActivity
                                    }
                                })
                }
                PLTRadioRow(symbol: "mappin.slash",
                            tone: .neutral,
                            title: "Aucun lieu",
                            selected: selectedPlaceID == nil,
                            showsSeparator: false,
                            action: { selectedPlaceID = nil })
            }
            activitySection
        }
    }

    /// Les trois types courants, plus celui de la session quand il en sort (perso, trajet) : la sélection reste visible.
    private var typeChoices: [ActivityType] {
        let list: [ActivityType] = [.work, .education, .shopping]
        return list.contains(activity) ? list : list + [activity]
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
                if !isSaved && endDate > startDate {
                    PLTDayRuler(day: day, block: DateInterval(start: startDate, end: endDate), tone: activity.tone, others: dayOthers, marks: dayMarks,
                                latest: Date(), calendar: calendar) { (next: DateInterval) in show(start: next.start, end: next.end) }
                        .padding(.bottom, Theme.Spacing.xs)
                }
                DatePicker("Date", selection: $day, in: ...Date(), displayedComponents: [.date])
                    .frame(minHeight: 44)
                DatePicker("Début", selection: $startTime, displayedComponents: [.hourAndMinute])
                    .frame(minHeight: 44)
                DatePicker(endsNextDay ? "Fin, le lendemain" : "Fin", selection: $endTime, displayedComponents: [.hourAndMinute])
                    .frame(minHeight: 44)
            }
            let slots: [SessionInterval] = isSaved ? [] : proposals(now: Date())
            if !slots.isEmpty {
                DOFlowLayout {
                    ForEach(slots, id: \.start) { (slot: SessionInterval) in
                        DOPill(title: PlanningSupport.range(start: slot.start, end: slot.end),
                               isOn: slot.start == startDate && slot.end == endDate) { show(start: slot.start, end: slot.end) }
                    }
                }
                .sensoryFeedback(.selection, trigger: startTime)
            }
        }
    }

    // MARK: Enregistrement

    private func save() {
        // Un second toucher pendant la fermeture n'ajoute pas la session deux fois.
        if isSaved || !errors.isEmpty { return }
        // Les heures viennent d'être relues et enregistrées : plus rien à confirmer, même depuis le planning.
        let session = WorkSession(activity: activity,
                                  start: startDate,
                                  end: endDate,
                                  place: selectedPlace,
                                  source: source,
                                  isConfirmed: true,
                                  note: "")
        context.insert(session)
        do {
            try context.save()
        } catch {
            context.delete(session)
            saveFailed = true
            return
        }
        isSaved = true
        LiveActivityService.sessionDidChange()
        let uid: UUID = session.uid
        let ctx: ModelContext = context
        undoCenter?.register(message: "Session ajoutée") {
            guard let added = SessionControls.find(uid, in: ctx) else { return }
            BreakStore.shared.deleteAll(sessionUID: uid)
            ctx.delete(added)
            ctx.saveOrReport()
            LiveActivityService.sessionDidChange()
        }
        dismiss()
    }
}
