import SwiftUI

/// Noms lisibles des types de notifications.
enum QuoNotificationTypes {
    static func title(_ type: String) -> String {
        switch type {
        case "arrival": return "Arrivées détectées"
        case "departure": return "Départs détectés"
        default: return ModuleRegistry.definition(for: type).map { ModuleIcons.shortTitle(for: $0) } ?? type
        }
    }
}

/// Module smart_notifications (section 123) : ce qui a le droit de te déranger, et quand.
struct SmartNotificationsView: View {
    @Environment(\.palette) private var palette
    @State private var preferences: NotificationPreferences = NotificationPreferencesStore().load()
    @State private var proposal: String? = NotificationHistoryStore().proposal(now: Date())
    @State private var knownTypes: [String] = SmartNotificationsView.types()
    @State private var showClear: Bool = false

    /// Arrivées et départs, plus les modules qui ont déjà envoyé un rappel ou qui sont coupés.
    private static func types() -> [String] {
        let store: NotificationHistoryStore = NotificationHistoryStore()
        let seen: Set<String> = Set(store.traces.map { $0.type })
            .union(NotificationPreferencesStore().load().mutedTypes)
            .union(reminderModules.filter { ModuleFlag.isEnabled($0) })
            .subtracting(["arrival", "departure", "focus", "vacation_mode"])
        return ["arrival", "departure"] + seen.sorted()
    }

    private static let reminderModules: Set<String> = ["morning_brief", "end_of_day_countdown", "departure_checklist",
                                                       "missing_hours", "badge_reminder", "vacation_prep"]

    var body: some View {
        let allowed: Int = knownTypes.filter { preferences.allows($0) }.count
        return PLTHeroScreen(title: "Notifications") {
            PLTHeroFigure("\(allowed)", suffix: "/ \(knownTypes.count) autorisées")
            if preferences.quietHoursOn {
                PLTHeroCaption("Silence de \(hourText(preferences.quietStartHour)) à \(hourText(preferences.quietEndHour))")
            }
        } content: {
            NotificationAccessBanner(title: "Aucune notification ne part")
            if let type = proposal { proposalCard(type) }
            typesCard
            quietCard
            limitCard
            Button("Effacer l'historique", role: .destructive) { showClear = true }
                .buttonStyle(.pltText)
        }
        .onChange(of: preferences) { (_: NotificationPreferences, value: NotificationPreferences) in
            NotificationPreferencesStore().save(value)
            Task { await NotificationCoordinator.sweep() }
        }
        .confirmationDialog("Effacer l'historique ?", isPresented: $showClear, titleVisibility: .visible) {
            Button("Effacer", role: .destructive) {
                NotificationHistoryStore().clear()
                proposal = nil
            }
            Button("Annuler", role: .cancel) { }
        } message: {
            Text("J'oublie quelles notifications t'as ouvertes. Tes réglages restent.")
        }
    }

    private func proposalCard(_ type: String) -> some View {
        PLTCard {
            Text("T'as laissé passer 5 rappels de suite")
                .font(.headline)
            Text("\(QuoNotificationTypes.title(type)) : je les coupe ?")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            HStack(spacing: Theme.Spacing.s) {
                Button("Couper") { answer(type, mute: true) }
                    .buttonStyle(.pltPrimary)
                Button("Garder") { answer(type, mute: false) }
                    .buttonStyle(.pltSecondary)
            }
        }
    }

    private func answer(_ type: String, mute: Bool) {
        NotificationHistoryStore().answerProposal(type: type, now: Date())
        if mute { preferences.setMuted(type, true) }
        proposal = nil
    }

    private var quietCard: some View {
        PLTCard {
            Toggle("Heures silencieuses", isOn: $preferences.quietHoursOn)
                .font(.headline)
                .frame(minHeight: 44)
            if preferences.quietHoursOn {
                hourPicker("Silence à partir de", selection: $preferences.quietStartHour)
                hourPicker("Jusqu'à", selection: $preferences.quietEndHour)
            }
        }
    }

    private func hourText(_ hour: Int) -> String {
        return Formatting.clock(minutesFromMidnight: hour * 60)
    }

    private func hourPicker(_ title: String, selection: Binding<Int>) -> some View {
        PLTPickerRow(title, selection: selection) {
            ForEach(0..<24, id: \.self) { (hour: Int) in
                Text(hourText(hour)).tag(hour)
            }
        }
    }

    private var limitCard: some View {
        PLTCard {
            PLTStepperRow("Maximum par jour", valueText: "\(preferences.maxPerDay) détections, \(preferences.maxPerDay) rappels",
                          value: $preferences.maxPerDay, in: 1...20)
        }
    }

    private var typesCard: some View {
        PLTCard {
            ForEach(knownTypes, id: \.self) { (type: String) in
                Toggle(QuoNotificationTypes.title(type), isOn: binding(type))
                    .frame(minHeight: 44)
            }
        }
    }

    private func binding(_ type: String) -> Binding<Bool> {
        return Binding<Bool>(get: { preferences.allows(type) },
                             set: { (isOn: Bool) in preferences.setMuted(type, !isOn) })
    }
}

/// Module vacation_mode (section 73).
struct VacationModeView: View {
    @Environment(GeofenceService.self) private var geofence
    @Environment(ModuleStore.self) private var modules
    @State private var pause: VacationPause? = VacationPauseStore().load()
    @State private var firstDay: Date = Date()
    @State private var lastDay: Date = Date().addingTimeInterval(7 * 86_400)
    @State private var hasEnd: Bool = true
    @State private var isPrefilled: Bool = false

    private var current: VacationPause? {
        guard let p = pause, !p.isOver(Date()) else { return nil }
        return p
    }

    /// Pause prévue qui n'a pas commencé.
    private var isScheduled: Bool {
        guard let p = current else { return false }
        return p.start > Date()
    }

    var body: some View {
        PLTHeroScreen(title: "Mode vacances") {
            ToolHeadline(QuoVacationRules.stateText(current, now: Date(), calendar: Calendar.current))
        } content: {
            FactsReader { facts in
                VStack(spacing: Theme.Spacing.m) {
                    if facts.running != nil {
                        PLTBanner(kind: .warning, title: "Une session tourne encore",
                                  message: "Arrête-la, sinon elle compte jusqu'à ton départ du lieu.")
                    }
                    if current == nil { formCard }
                }
                .task { prefill(facts.leaves) }
            }
            DOMention(text: "En pause : aucune arrivée détectée, aucun rappel.")
            if modules.isActive("leave") {
                PLTListGroup {
                    NavigationLink {
                        CongesView()
                    } label: {
                        PLTRow(symbol: "calendar", title: "Poser des congés sur ces dates", showsChevron: true, showsSeparator: false)
                    }
                    .buttonStyle(.plain)
                }
            }
        } bar: {
            if current != nil {
                Button(isScheduled ? "Annuler la pause" : "Reprendre maintenant") { apply(nil) }
                    .buttonStyle(.pltPrimary)
            } else {
                Button("Mettre en pause") {
                    apply(QuoVacationRules.pause(firstDay: firstDay, lastDay: hasEnd ? lastDay : nil, calendar: Calendar.current))
                }
                .buttonStyle(.pltPrimary)
            }
        }
    }

    /// Ton congé noté ou les vacances scolaires donnent les dates : il reste à valider.
    private func prefill(_ leaves: [LeaveFact]) {
        if isPrefilled { return }
        isPrefilled = true
        let calendar: Calendar = Calendar.current
        let store: SchoolCalendarStore = SchoolCalendarStore()
        let breaks: [DateInterval] = SchoolCalendarRules.breaks(store.allBreaks(), zone: store.zone, calendar: calendar)
            .map { DateInterval(start: $0.start, end: $0.end) }
        let dates = QuoVacationRules.suggestion(leaves: leaves, breaks: breaks, now: Date(), calendar: calendar)
        firstDay = dates.first
        lastDay = dates.last
    }

    private var formCard: some View {
        PLTCard {
            DatePicker("Premier jour", selection: $firstDay, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                .frame(minHeight: 44)
            Toggle("Je connais la date de fin", isOn: $hasEnd)
                .frame(minHeight: 44)
            if hasEnd {
                DatePicker("Dernier jour", selection: $lastDay, in: Calendar.current.startOfDay(for: firstDay)..., displayedComponents: .date)
                    .frame(minHeight: 44)
            }
        }
    }

    private func apply(_ value: VacationPause?) {
        pause = value
        VacationPauseStore().save(value)
        geofence.refreshMonitoredPlaces(checkExisting: value == nil)
        let resume: Date? = value?.end.flatMap { QuoText.date(on: $0, minutes: 9 * 60, calendar: Calendar.current) }
        Task {
            NotificationCoordinator.cancel(moduleID: "vacation_mode", key: "reprise")
            if let resume = resume {
                await NotificationCoordinator.scheduleExact(moduleID: "vacation_mode", key: "reprise", at: resume, title: "Re-bienvenue",
                                                            body: "Le suivi reprend. Ouvre l'app une fois pour vérifier que tout tourne.")
            }
            await NotificationCoordinator.sweep()
        }
    }
}

/// Module vacation_prep (section 119).
struct VacationPrepView: View {
    @Environment(\.palette) private var palette
    @Environment(ModuleStore.self) private var modules
    @State private var data: QuoPrepData = QuoStores.prep.load(defaultValue: QuoPrepData())
    @State private var hasDate: Bool = QuoStores.prep.load(defaultValue: QuoPrepData()).departure != nil
    @State private var knownDeparture: Date?

    private var active: Set<String> {
        return Set(ModuleRegistry.all.map { $0.id }.filter { modules.isActive($0) })
    }

    private var departure: Binding<Date> {
        return Binding<Date>(get: { data.departure ?? knownDeparture ?? Date().addingTimeInterval(14 * 86_400) },
                             set: { (d: Date) in data.departure = d })
    }

    var body: some View {
        let steps: [QuoPrepStep] = QuoPrepRules.steps(active: active)
        let left: Int = QuoPrepRules.remaining(data, active: active)
        return PLTHeroScreen(title: "Prêt à partir") {
            if left == 0 {
                ToolHeadline("T'es prêt, bonnes vacances")
            } else {
                PLTHeroFigure("\(steps.count - left)", suffix: "/ \(steps.count) étapes")
            }
            PLTSegmentBar(done: steps.count - left, total: steps.count)
        } content: {
            if data.departure != nil {
                NotificationAccessBanner(onGranted: { Task { await QuotidienReminders.sync("vacation_prep", facts: AppFacts()) } })
            }
            FactsReader { facts in
                PLTListGroup {
                    ForEach(steps) { step in
                        stepRow(step, isLast: step.id == steps.last?.id)
                    }
                }
                .onAppear { prefill(facts.leaves) }
            }
            PLTCard {
                Toggle("J'ai une date de départ", isOn: $hasDate)
                    .frame(minHeight: 44)
                if hasDate {
                    DatePicker("Départ", selection: departure, displayedComponents: .date)
                        .frame(minHeight: 44)
                    Text("Rappel 3 jours avant, à 18:00")
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            if !data.done.isEmpty {
                Button("Tout décocher pour un prochain départ") { data.done = [] }
                    .buttonStyle(.pltText)
            }
        }
        .onChange(of: hasDate) { (_: Bool, isOn: Bool) in
            data.departure = isOn ? departure.wrappedValue : nil
        }
        .onChange(of: data) { (_: QuoPrepData, value: QuoPrepData) in
            QuoStores.prep.save(value)
            Task { await QuotidienReminders.sync("vacation_prep", facts: AppFacts()) }
        }
    }

    /// Congé noté, période bloquée, pause programmée : l'app le sait déjà.
    private func prefill(_ leaves: [LeaveFact]) {
        let now: Date = Date()
        let leave: LeaveFact? = QuoPrepRules.nextLeave(leaves, now: now, calendar: Calendar.current)
        knownDeparture = leave?.startDay
        let blocked: [DateInterval] = HorStores.activeBlocks(modules.isActive("blocked_periods"))
            .filter { $0.endDay >= $0.startDay }.map { DateInterval(start: $0.startDay, end: $0.endDay) }
        data.done.formUnion(QuoPrepRules.alreadyDone(leave: leave, pause: VacationPauseStore().load(), blockedDays: blocked, now: now))
    }

    /// La coche à gauche, le reste de la ligne ouvre l'étape.
    private func stepRow(_ step: QuoPrepStep, isLast: Bool) -> some View {
        let isDone: Bool = data.done.contains(step.id)
        return HStack(spacing: 0) {
            Button {
                if isDone { data.done.remove(step.id) } else { data.done.insert(step.id) }
            } label: {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isDone ? palette.success : palette.textTertiary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, Theme.Spacing.s)
            .accessibilityLabel("\(step.title), \(isDone ? "fait" : "à faire")")
            .accessibilityHint(isDone ? "Décocher" : "Cocher")
            stepLink(step, isLast: isLast)
        }
    }

    @ViewBuilder
    private func stepLink(_ step: QuoPrepStep, isLast: Bool) -> some View {
        if step.id == "employer" {
            ShareLink(item: QuoPrepRules.employerMessage(departure: data.departure, calendar: Calendar.current)) {
                PLTRow(title: step.title, showsChevron: true, showsSeparator: !isLast)
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink {
                stepDestination(step)
            } label: {
                PLTRow(title: step.title, showsChevron: true, showsSeparator: !isLast)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func stepDestination(_ step: QuoPrepStep) -> some View {
        switch step.id {
        case "planning": PlanningView()
        case "export": ReglagesView()
        case "state": DiagnosticView()
        default: ModuleScreenHost(moduleID: step.moduleID ?? step.id)
        }
    }
}

/// Case à cocher : la coche et le texte portent l'information, pas seulement la couleur.
struct QuoCheckLabel: View {
    @Environment(\.palette) private var palette
    let title: String
    let isOn: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isOn ? palette.success : palette.textTertiary)
                .accessibilityHidden(true)
            Text(title)
                .font(.body)
                .foregroundStyle(palette.textPrimary)
                .strikethrough(isOn)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}
