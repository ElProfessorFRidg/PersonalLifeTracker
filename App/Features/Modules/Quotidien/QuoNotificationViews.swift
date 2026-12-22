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
                                                       "badge_reminder", "vacation_prep"]

    var body: some View {
        PLTScreen(title: "Notifications") {
            if let type = proposal { proposalCard(type) }
            quietCard
            limitCard
            typesSection
            honestyCard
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
                Text("Les rappels programmés par les fonctions restent toujours muets de 22:00 à 05:00, même si tu réduis la plage.")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    private func hourPicker(_ title: String, selection: Binding<Int>) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: Theme.Spacing.s)
            Picker(title, selection: selection) {
                ForEach(0..<24, id: \.self) { (hour: Int) in
                    Text(Formatting.clock(minutesFromMidnight: hour * 60)).tag(hour)
                }
            }
            .labelsHidden()
        }
        .frame(minHeight: 44)
    }

    private var limitCard: some View {
        PLTCard {
            Stepper(value: $preferences.maxPerDay, in: 1...20) {
                Text("\(preferences.maxPerDay) par jour au maximum")
                    .font(.headline)
            }
            .frame(minHeight: 44)
            Text("Compté à part pour les détections et pour les rappels. Au-delà, la question reste dans l'app, sans te déranger.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var typesSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Ce que j'ai le droit d'envoyer")
            PLTCard {
                ForEach(knownTypes, id: \.self) { (type: String) in
                    Toggle(QuoNotificationTypes.title(type), isOn: binding(type))
                        .frame(minHeight: 44)
                }
            }
        }
    }

    private func binding(_ type: String) -> Binding<Bool> {
        return Binding<Bool>(get: { preferences.allows(type) },
                             set: { (isOn: Bool) in preferences.setMuted(type, !isOn) })
    }

    private var honestyCard: some View {
        PLTCard {
            Text("Ce que je sais vraiment")
                .font(.headline)
            Text("iOS ne me dit pas si t'as vu une notification. « Ignorée » veut dire ni ouverte ni utilisée en 24 h. Je ne coupe jamais rien sans ton accord, et tout reste sur ton tel.")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            Button("Effacer l'historique") { showClear = true }
                .frame(minHeight: 44)
        }
    }
}

/// Module vacation_mode (section 73).
struct VacationModeView: View {
    @Environment(\.palette) private var palette
    @Environment(GeofenceService.self) private var geofence
    @Environment(ModuleStore.self) private var modules
    @State private var pause: VacationPause? = VacationPauseStore().load()
    @State private var firstDay: Date = Date()
    @State private var lastDay: Date = Date().addingTimeInterval(7 * 86_400)
    @State private var hasEnd: Bool = true

    private var current: VacationPause? {
        guard let p = pause, !p.isOver(Date()) else { return nil }
        return p
    }

    var body: some View {
        PLTScreen(title: "Mode vacances") {
            stateCard
            if current == nil { formCard }
            FactsReader { facts in
                if facts.running != nil {
                    PLTBanner(kind: .warning, title: "Une session tourne encore",
                              message: "Arrête-la depuis l'Accueil avant de partir, sinon elle compte jusqu'à ton départ du lieu.")
                }
            }
            if modules.isActive("leave") {
                NavigationLink {
                    CongesView()
                } label: {
                    PLTListGroup {
                        PLTRow(symbol: "calendar.badge.plus", title: "Poser des congés sur ces dates",
                               subtitle: "Le mode vacances ne pose rien tout seul.", showsChevron: true, showsSeparator: false)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var stateCard: some View {
        PLTCard {
            Text(QuoVacationRules.stateText(current, now: Date(), calendar: Calendar.current))
                .font(.title3.weight(.semibold))
            Text("Pendant la pause : aucune arrivée détectée, aucune notification de détection, aucun rappel. Tu peux toujours saisir tes heures à la main.")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            if current != nil {
                Button("Reprendre maintenant") { apply(nil) }
                    .buttonStyle(.pltPrimary)
            }
        }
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
            Button("Mettre en pause") {
                apply(QuoVacationRules.pause(firstDay: firstDay, lastDay: hasEnd ? lastDay : nil, calendar: Calendar.current))
            }
            .buttonStyle(.pltPrimary)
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

    private var active: Set<String> {
        return Set(ModuleRegistry.all.map { $0.id }.filter { modules.isActive($0) })
    }

    private var departure: Binding<Date> {
        return Binding<Date>(get: { data.departure ?? Date().addingTimeInterval(14 * 86_400) },
                             set: { (d: Date) in data.departure = d })
    }

    var body: some View {
        let steps: [QuoPrepStep] = QuoPrepRules.steps(active: active)
        let left: Int = QuoPrepRules.remaining(data, active: active)
        return PLTScreen(title: "Prêt à partir") {
            PLTCard {
                Text(left == 0 ? "T'es prêt, bonnes vacances." : (left == 1 ? "Plus qu'une étape." : "Encore \(left) étapes."))
                    .font(.title3.weight(.semibold))
                Toggle("J'ai une date de départ", isOn: $hasDate)
                    .frame(minHeight: 44)
                if hasDate {
                    DatePicker("Départ", selection: departure, displayedComponents: .date)
                        .frame(minHeight: 44)
                    Text("Je te rappelle la liste 3 jours avant, à 18:00.")
                        .font(.footnote)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            ForEach(steps) { step in
                stepCard(step)
            }
            if !data.done.isEmpty {
                Button("Tout décocher pour un prochain départ") { data.done = [] }
                    .frame(maxWidth: .infinity, minHeight: 44)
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

    private func stepCard(_ step: QuoPrepStep) -> some View {
        let isDone: Bool = data.done.contains(step.id)
        return PLTCard {
            Button {
                if isDone { data.done.remove(step.id) } else { data.done.insert(step.id) }
            } label: {
                QuoCheckLabel(title: step.title, detail: step.detail, isOn: isDone)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isDone ? .isSelected : [])
            if !isDone { stepAction(step) }
        }
    }

    @ViewBuilder
    private func stepAction(_ step: QuoPrepStep) -> some View {
        switch step.id {
        case "leave", "blocked", "vacation":
            if let id = step.moduleID {
                openLink { ModuleScreenHost(moduleID: id) }
            }
        case "employer":
            ShareLink(item: QuoPrepRules.employerMessage(departure: data.departure, calendar: Calendar.current)) {
                Label("Préparer le message", systemImage: "square.and.arrow.up")
                    .frame(minHeight: 44)
            }
        case "export":
            openLink { ReglagesView() }
        case "state":
            openLink { DiagnosticView() }
        default:
            EmptyView()
        }
    }

    private func openLink<Destination: View>(@ViewBuilder _ destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            Label("Ouvrir", systemImage: "arrow.right.circle")
                .frame(minHeight: 44)
        }
    }
}

/// Case à cocher : la coche et le texte portent l'information, pas seulement la couleur.
struct QuoCheckLabel: View {
    @Environment(\.palette) private var palette
    let title: String
    var detail: String? = nil
    let isOn: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(isOn ? palette.success : palette.textTertiary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(palette.textPrimary)
                    .strikethrough(isOn)
                if let detail = detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}
