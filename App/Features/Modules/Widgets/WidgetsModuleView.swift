import SwiftUI
import UIKit
import ActivityKit
import AppIntents

/// Écran du module : ce qui marche vraiment sur cet iPhone, deux réglages, et comment ajouter un widget.
struct WidgetsModuleView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ModuleStore.self) private var modules
    @Environment(AppSettings.self) private var settings
    @AppStorage(LiveActivitySettings.enabledKey) private var liveActivityOn: Bool = true
    @AppStorage(LiveActivitySettings.showPlaceKey) private var showPlace: Bool = true
    @State private var isAuthorized: Bool = false
    /// Dernière lecture par un widget. Nil : aucun ne l'a encore fait.
    @State private var lastRead: Date? = nil
    /// Fonction touchée dans l'aperçu du widget.
    @State private var openedTool: String? = nil

    private var service: LiveActivityService? { return LiveActivityService.shared }

    var body: some View {
        PLTHeroScreen(title: "Widgets et écran verrouillé") {
            ToolHeadline(headline)
        } content: {
            if !isOn {
                PLTBanner(kind: .info, title: "Module désactivé", message: "Les widgets restent vides.", actionTitle: "L'activer",
                          action: { modules.setEnabled(LiveActivityService.moduleID, true) })
            }
            stateSection
            previewSection
            howToSection
            siriSection
        }
        .toolSettings {
            PLTCard {
                Toggle("Affichage en direct pendant une session", isOn: $liveActivityOn)
                    .frame(minHeight: 44)
                Toggle("Montrer le nom du lieu", isOn: $showPlace)
                    .frame(minHeight: 44)
            }
        }
        .navigationDestination(item: $openedTool) { (id: String) in ModuleScreenHost(moduleID: id).modifier(ToolOpening(id: id)) }
        .onAppear { refresh() }
        .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
            if phase == .active { refresh() }
        }
        .onChange(of: liveActivityOn) { (_: Bool, _: Bool) in service?.sync() }
        .onChange(of: showPlace) { (_: Bool, _: Bool) in service?.sync() }
    }

    private var isOn: Bool { return modules.isActive(LiveActivityService.moduleID) }

    private var headline: String {
        if !isOn { return "Désactivé" }
        if !isAuthorized || !widgetsWork { return "À régler" }
        return service?.isShown == true ? "Affiché en ce moment" : "Prêt"
    }

    private func refresh() {
        isAuthorized = ActivityAuthorizationInfo().areActivitiesEnabled
        lastRead = WidgetReceipt.last()
        service?.sync()
    }

    // MARK: État réel

    private var stateSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTListGroup {
                PLTRow(symbol: "lock.iphone", tone: isAuthorized ? .accent : .danger, title: "Affichage en direct",
                       subtitle: liveStatus)
                PLTRow(symbol: "square.grid.2x2.fill", tone: widgetsWork ? .accent : .danger, title: "Données des widgets",
                       subtitle: widgetStatus, showsSeparator: false)
            }
            if !isAuthorized {
                Button("Réglages de l'iPhone") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.pltSecondary)
            } else if canRelaunch {
                Button("Relancer l'affichage") { service?.relaunch() }
                    .buttonStyle(.pltPrimary)
            }
        }
    }

    private var canRelaunch: Bool {
        guard let service = service else { return false }
        return liveActivityOn && service.hasRunningSession && !service.isShown && isOn
    }

    private var liveStatus: String {
        if !isAuthorized { return "Refusé par iOS. Active « Activités en direct » pour Life Tracker dans les Réglages." }
        if !liveActivityOn { return "Autorisé, mais coupé ici." }
        guard let service = service else { return "Autorisé." }
        if service.isShown { return "Affiché pour ta session en cours." }
        if !service.hasRunningSession { return "Autorisé. S'affichera pendant ta prochaine session." }
        switch service.problem {
        case .needsForeground: return "Autorisé. iOS attend que l'app soit ouverte pour l'afficher."
        case .tooMany: return "iOS en affiche déjà trop. Ferme une autre activité en direct."
        case .refused, .other: return "iOS a refusé de l'afficher."
        case nil: return "Autorisé, mais pas affiché. Tu l'as peut-être balayé."
        }
    }

    private var widgetsWork: Bool { return service?.lastWriteSucceeded != false }

    private var widgetStatus: String {
        if !widgetsWork { return "Ta signature bloque le partage. Signe l'app en gardant les extensions." }
        guard let date = lastRead else { return "Envoyées, pas encore lues par un widget." }
        let calendar: Calendar = Calendar.current
        let clock: String = Formatting.clock(date, calendar: calendar)
        if calendar.isDateInToday(date) { return "Lues par un widget à \(clock)." }
        return "Lues par un widget \(DonneesText.dayTitle(date, calendar: calendar)) à \(clock)."
    }

    // MARK: Siri

    /// Les phrases déclarées dans `LifeTrackerShortcuts`, telles qu'il faut les dire.
    private static let phrases: [(symbol: String, text: String)] = [
        ("play.fill", "Démarre mon taf avec Life Tracker"),
        ("stop.fill", "Arrête ma session avec Life Tracker"),
        ("square.and.pencil", "Note un truc dans Life Tracker"),
        ("clock", "Mes heures de la semaine avec Life Tracker"),
        ("calendar", "Mon prochain créneau avec Life Tracker"),
        ("eurosign.circle", "Ma paie du mois avec Life Tracker"),
        ("square.grid.2x2", "Ouvre mes frais dans Life Tracker"),
        ("bubble.right", "Je suis en retard avec Life Tracker"),
        ("text.bubble", "Demande à Life Tracker")
    ]

    private var siriSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Siri")
            PLTListGroup {
                ForEach(WidgetsModuleView.phrases, id: \.text) { phrase in
                    PLTRow(symbol: phrase.symbol, title: phrase.text, showsSeparator: phrase.text != WidgetsModuleView.phrases.last?.text)
                }
            }
            ShortcutsLink()
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: Aperçu

    /// Le vrai dessin du widget « Pour toi », avec tes propositions du moment.
    private var previewSection: some View {
        FactsReader { (facts: AppFacts) in
            let now: Date = Date()
            let calendar: Calendar = Calendar.current
            let active: Set<String> = Set(ModuleRegistry.all.map { $0.id }.filter { modules.isActive($0) })
            let picks: [WidgetPick] = SmartPicksReader.picks(spot: .home, facts: facts, active: active, now: now, calendar: calendar)
                .prefix(WidgetSnapshotBuilder.maximumPicks)
                .map { WidgetSnapshotBuilder.pick($0, symbol: ModuleIcons.symbol(for: $0.moduleID)) }
            let slot: WidgetSnapshot.Slot? = WidgetSnapshotBuilder.upcoming(facts.withoutLeaveShifts(calendar: calendar).shifts, now: now).first
            VStack(alignment: .leading, spacing: 12) {
                PLTSectionHeader(title: "Aperçu")
                WidgetPlanFace(slots: WidgetSnapshotBuilder.plan(facts, classes: EcoleClasses.slots(facts: facts, snapshot: EcoleSnapshotLoader.load(), active: active, from: now,
                                                                                                    days: WidgetSnapshotBuilder.planDays, calendar: calendar),
                                                                 now: now, calendar: calendar), now: now, calendar: calendar, size: .medium)
                    .padding(Theme.Spacing.m)
                    .frame(maxWidth: 364)
                    .frame(height: 158)
                    .background(LinearGradient(colors: [top(.neutral), Theme.dark.background], startPoint: .top, endPoint: .bottom),
                                in: RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
                    .frame(maxWidth: .infinity)
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                WidgetPicksFace(picks: picks, quiet: WidgetTexts.next(slot, now: now, calendar: calendar), size: .medium)
                    .padding(Theme.Spacing.m)
                    .frame(maxWidth: 364)
                    .frame(height: 158)
                    .background(LinearGradient(colors: [top(picks.first?.tone ?? .neutral), Theme.dark.background], startPoint: .top, endPoint: .bottom),
                                in: RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
                    .frame(maxWidth: .infinity)
                    .buttonStyle(.pltTap)
                    // Une ligne touchée ouvre sa fonction, comme dans le widget, mais par-dessus cet écran.
                    .environment(\.openURL, OpenURLAction { (url: URL) in
                        openedTool = WidgetLink.moduleID(url)
                        return .handled
                    })
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                city(facts, now: now, calendar: calendar)
                HStack(spacing: Theme.Spacing.m) {
                    tile("savings", tone: .work, empty: "Bocal d'épargne", face: jar.map { WidgetJarFace(jar: $0) })
                    tile("exam_mode", tone: .study, empty: "Examens", face: exam(facts, now: now, calendar: calendar).map {
                        WidgetExamFace(name: $0.name, days: $0.days(at: now, calendar: calendar))
                    })
                }
                .frame(maxWidth: 364)
                .frame(maxWidth: .infinity)
                tile(Todos.moduleID, tone: .neutral, empty: "À faire", face: tasks(now: now, calendar: calendar).map {
                    WidgetTodoFace(tasks: $0, now: now, calendar: calendar, size: .medium).allowsHitTesting(false)
                })
                .frame(maxWidth: 364)
                .frame(maxWidth: .infinity)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                HStack(spacing: Theme.Spacing.m) {
                    tile(UntilPayday.moduleID, tone: .work, empty: "Jusqu'à la paie", face: payday(facts, now: now, calendar: calendar).map {
                        WidgetPaydayFace(payday: $0, now: now, calendar: calendar)
                    })
                    Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                }
                .frame(maxWidth: 364)
                .frame(maxWidth: .infinity)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                tile("big_day", tone: .neutral, empty: "Le jour J", face: bigDays(now: now, calendar: calendar).map {
                    WidgetBigDayFace(days: $0, now: now, calendar: calendar, isWide: true)
                })
                .frame(maxWidth: 364)
                .frame(maxWidth: .infinity)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
        }
    }

    @ViewBuilder
    private func city(_ facts: AppFacts, now: Date, calendar: Calendar) -> some View {
        if modules.isActive("heatmap") {
            let blocks: [CityBlock] = CityMonth.blocks(facts: facts, month: FactPeriods.month(now, calendar: calendar), now: now, calendar: calendar)
            Button { openedTool = "heatmap" } label: {
                WidgetCityFace(title: WidgetCityFace.title(now, calendar: calendar), blocks: blocks, size: .medium)
                    .padding(Theme.Spacing.m)
                    .frame(maxWidth: 364)
                    .frame(height: 158)
                    .background { CitySky(hour: calendar.component(.hour, from: now)) }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.pltTap)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
    }

    private var jar: WidgetSnapshot.Jar? {
        return modules.isActive("savings") ? WidgetSnapshotBuilder.jar(ArgentSavingsData.load().goals, symbol: settings.currency.symbol) : nil
    }

    private func exam(_ facts: AppFacts, now: Date, calendar: Calendar) -> WidgetSnapshot.Exam? {
        if !modules.isActive("exam_mode") { return nil }
        return WidgetSnapshotBuilder.exam(ExamModeStore().period(), facts: facts, school: EcoleSnapshotLoader.load(), now: now, calendar: calendar)
    }

    private func payday(_ facts: AppFacts, now: Date, calendar: Calendar) -> WidgetSnapshot.Payday? {
        if !modules.isActive(UntilPayday.moduleID) && !modules.isActive("pay_date") { return nil }
        return WidgetSnapshotBuilder.payday(rule: NotedActions.paydayRule(facts: facts, now: now, calendar: calendar), plan: NotedActions.untilPayday(facts: facts, now: now, calendar: calendar), now: now, calendar: calendar)
    }

    private func tasks(now: Date, calendar: Calendar) -> [WidgetSnapshot.TodoLine]? {
        if !modules.isActive(Todos.moduleID) { return nil }
        let tasks: [WidgetSnapshot.TodoLine] = WidgetSnapshotBuilder.tasks(TodosData.load(), now: now, calendar: calendar)
        return tasks.isEmpty ? nil : tasks
    }

    private func bigDays(now: Date, calendar: Calendar) -> [WidgetSnapshot.BigDay]? {
        if !modules.isActive("big_day") { return nil }
        let days: [WidgetSnapshot.BigDay] = WidgetSnapshotBuilder.bigDays(BigDaysData.load(), now: now, calendar: calendar)
        return days.isEmpty ? nil : days
    }

    /// Un petit widget. Sans rien à montrer, son nom et un plus : un toucher ouvre la fonction qui le remplit.
    private func tile<Face: View>(_ moduleID: String, tone: PLTTone, empty: String, face: Face?) -> some View {
        Button { openedTool = moduleID } label: {
            Group {
                if let face = face {
                    face
                } else {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Theme.dark.textSecondary)
                        Text(empty)
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Theme.dark.textPrimary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
            .padding(Theme.Spacing.m)
            .frame(maxWidth: .infinity)
            .frame(height: 158)
            .background(LinearGradient(colors: [top(tone), Theme.dark.background], startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
        }
        .buttonStyle(.pltTap)
    }

    private func top(_ tone: PLTTone) -> Color {
        switch tone {
        case .work: return Theme.dark.heroWork
        case .study: return Theme.dark.heroStudy
        case .errand: return Theme.dark.heroErrand
        case .accent, .danger, .neutral: return Theme.dark.heroNeutral
        }
    }

    // MARK: Mode d'emploi

    private var howToSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Ajouter un widget")
            PLTListGroup {
                PLTRow(title: "Écran d'accueil", subtitle: "Appui long, Modifier, Ajouter un widget, Life Tracker")
                PLTRow(title: "Écran verrouillé", subtitle: "Appui long, Personnaliser, zone des widgets", showsSeparator: false)
            }
            DOMention(text: "iOS coupe l'affichage après 8 h.",
                      detail: "Ouvre l'app pour le relancer, ta session continue. Si une arrivée est détectée app fermée, iOS m'interdit de lancer l'affichage : touche la notification ou ouvre l'app.")
        }
    }
}
