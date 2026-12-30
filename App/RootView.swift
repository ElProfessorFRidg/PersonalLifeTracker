import CoreSpotlight
import EventKit
import SwiftUI
import SwiftData

/// Racine : onboarding au premier lancement, ensuite les quatre onglets. Applique le thème (palette) à tout l'arbre.
struct RootView: View {
    @Environment(GeofenceService.self) private var geofence
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var undoCenter: UndoCenter = UndoCenter()

    var body: some View {
        Group {
            if let screen = UITestLaunch.screen {
                NavigationStack { screen }
            } else if settings.hasCompletedOnboarding {
                MainTabView()
            } else {
                OnboardingView(onDone: {
                    settings.hasCompletedOnboarding = true
                    // Tout est neuf pour qui arrive : rien à annoncer.
                    News.markRead()
                })
            }
        }
        .overlay(alignment: .bottom) {
            UndoToastView()
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.bottom, 64 + undoCenter.barHeight)
        }
        .environment(undoCenter)
        .overlay { if settings.hasCompletedOnboarding { AccueilPluie() } }
        .onReceive(NotificationCenter.default.publisher(for: .pltShake)) { _ in shaken() }
        .onOpenURL { (url: URL) in AppEntry.shared.open(url) }
        .modifier(SaveFailureAlert())
        .modifier(SecurityOverlay())
        .pltTheme()
        .onChange(of: settings.hasCompletedOnboarding, initial: true) { (_: Bool, isDone: Bool) in
            if isDone { modules.enableRecommendedOnce() }
        }
        .onChange(of: modules.isActive("place_discovery"), initial: true) { _, _ in
            geofence.discovery.refresh()
        }
        .onChange(of: scenePhase, initial: true) { (_: ScenePhase, phase: ScenePhase) in
            if phase == .active {
                CalendarPlanningSync.run(context: modelContext)
                SchoolZoneSync.run(context: modelContext)
                PaieTauxActions.followSmic(context: modelContext)
                PaieTauxActions.followInternship(context: modelContext)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            CalendarPlanningSync.run(context: modelContext)
        }
        .onChange(of: modules.isActive("undo_safety"), initial: true) { (_: Bool, isOn: Bool) in
            undoCenter.isEnabled = isOn
        }
        .onChange(of: scenePhase, initial: true) { (_: ScenePhase, phase: ScenePhase) in
            if phase == .active && modules.isActive("undo_safety") {
                UndoSnapshots.takeDailySnapshotIfDue(context: modelContext,
                                                     store: SnapshotStore(directory: SnapshotStore.defaultDirectory()),
                                                     now: Date(),
                                                     calendar: Calendar.current)
            }
        }
        .onChange(of: scenePhase, initial: true) { (_: ScenePhase, phase: ScenePhase) in
            // Sections 131 et 140 : indices datés et contrôle de l'horloge, sans timer ni polling.
            let recoveryOn: Bool = modules.isActive("battery_recovery")
            let clockOn: Bool = modules.isActive("clock_check")
            if !recoveryOn && !clockOn { return }
            if phase == .active {
                LifecycleChecks.sceneBecameActive(context: modelContext, batteryRecoveryOn: recoveryOn, clockCheckOn: clockOn)
            } else if phase == .background {
                LifecycleChecks.sceneWentToBackground(context: modelContext, batteryRecoveryOn: recoveryOn, clockCheckOn: clockOn)
            }
        }
    }

    /// Secouer annule la dernière action, même son message parti. Sinon, une surprise.
    private func shaken() {
        if undoCenter.undoLatest(within: 60) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else {
            NotificationCenter.default.post(name: .pltRain, object: nil)
        }
    }
}

extension Notification.Name {
    /// Fait tomber les heures de la semaine.
    static let pltRain: Notification.Name = Notification.Name("plt.rain")
}

enum AppTab: Hashable {
    case accueil
    case planning
    case lieux
    case stats
    case outils
}

/// Les 4 onglets de la maquette, plus Outils (accès direct à toutes les fonctions). Chaque onglet a sa NavigationStack : les écrans de contenu n'en ajoutent pas.
struct MainTabView: View {
    @State private var selection: AppTab = .accueil
    /// Change pour revenir à la racine de l'Accueil, sinon la session à corriger s'ouvrirait sous l'écran déjà poussé.
    @State private var accueilStack: UUID = UUID()
    @State private var entry: AppEntry = AppEntry.shared
    @State private var searchCall: Int = 0
    @Environment(GeofenceService.self) private var geofence
    @Environment(ModuleStore.self) private var modules
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase
    @Query private var places: [Place]
    @Query(filter: #Predicate<WorkSession> { $0.endDate == nil }) private var running: [WorkSession]

    /// Signature des lieux surveillés : dès qu'un lieu est ajouté, supprimé, déplacé ou reclassé, on réenregistre les zones.
    private var placesSignature: String {
        return places
            .map { (place: Place) -> String in "\(place.uid.uuidString)|\(place.latitude)|\(place.longitude)|\(place.radius)|\(place.typeRaw)|\(place.alsoWorksHere)" }
            .sorted()
            .joined(separator: ";")
    }

    var body: some View {
        tabs
            .onChange(of: placesSignature, initial: false) { (_: String, _: String) in
                geofence.refreshMonitoredPlaces()
            }
            .onAppear { showPendingCorrection() }
            .onChange(of: entry.action, initial: true) { (_: AppEntry.QuickAction?, action: AppEntry.QuickAction?) in
                if let action = action { perform(action) }
            }
            .onChange(of: entry.showsPlanning, initial: true) { (_: Bool, isAsked: Bool) in
                if !isAsked { return }
                entry.showsPlanning = false
                entry.openedModule = nil
                selection = .planning
            }
            .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
                if phase == .active { return }
                let open: [ModuleDefinition] = ModuleCatalog.everyModule().filter { modules.isActive($0.id) && ModuleScreens.hasScreen($0.id) }
                AppEntry.refreshShortcuts(isRunning: !running.isEmpty, active: Set(open.map { $0.id }))
                ToolSpotlight.refresh(active: open)
                ToolSpotlight.refresh(cards: WalletCardsData.load().cards)
                if phase == .background { LiveActivityService.shared?.preparePicks(base: settings.calculationBase) }
            }
            // Une fonction touchée dans la recherche ou les suggestions de l'iPhone.
            .onContinueUserActivity(CSSearchableItemActionType) { (activity: NSUserActivity) in show(activity) }
            .onContinueUserActivity(ToolSpotlight.activityType) { (activity: NSUserActivity) in show(activity) }
            .sheet(isPresented: $entry.showsImport, onDismiss: { selection = .planning }) {
                SharedPlanningSheet(pages: entry.pages, sheets: entry.sheets, text: entry.text)
            }
            .onChange(of: entry.openedModule?.id, initial: true) { (_: String?, id: String?) in
                // Un vieux raccourci « Recherche » ouvre la barre d'Outils.
                if id != "search" { return }
                entry.openedModule = nil
                selection = .outils
                searchCall += 1
            }
            .sheet(item: openedModule) { (module: OpenedModule) in
                OpenedModuleSheet(moduleID: module.id)
            }
            .onReceive(NotificationCenter.default.publisher(for: PendingCorrectionStore.changed)) { _ in
                showPendingCorrection()
            }
    }

    private var openedModule: Binding<OpenedModule?> {
        return Binding<OpenedModule?>(get: { entry.openedModule?.id == "search" ? nil : entry.openedModule }, set: { entry.openedModule = $0 })
    }

    /// Appui long sur l'icône. Le résultat se voit sur l'Accueil.
    private func perform(_ action: AppEntry.QuickAction) {
        entry.action = nil
        switch action {
        case .start, .stop:
            accueilStack = UUID()
            selection = .accueil
            _ = action == .start ? IntentActions.startWork(option: nil) : IntentActions.stopSession()
        case .planning:
            entry.openImport()
        }
    }

    private func show(_ activity: NSUserActivity) {
        if let card = ToolSpotlight.cardID(activity) {
            entry.wantedCard = card
            entry.openedModule = OpenedModule(id: WalletCards.moduleID)
        }
        if let id = ToolSpotlight.moduleID(activity) { entry.openedModule = OpenedModule(id: id) }
    }

    /// « Corriger » dans une notification : la session s'ouvre depuis l'Accueil.
    private func showPendingCorrection() {
        if PendingCorrectionStore().sessionUID == nil { return }
        accueilStack = UUID()
        selection = .accueil
    }

    /// Toucher l'onglet déjà ouvert ramène au début.
    private var tabChoice: Binding<AppTab> {
        return Binding<AppTab>(get: { return selection }, set: { (tab: AppTab) in
            if tab != selection {
                selection = tab
            } else if TabTop.go() && tab == .outils {
                // Déjà en haut d'Outils : retoucher l'onglet ouvre la recherche.
                searchCall += 1
            }
        })
    }

    private var tabs: some View {
        TabView(selection: tabChoice) {
            NavigationStack { AccueilView(onReviewPlaces: { selection = .lieux }) }
                .id(accueilStack)
                .tabItem { Label("Accueil", systemImage: "house") }
                .tag(AppTab.accueil)
            NavigationStack { PlanningView() }
                .tabItem { Label("Planning", systemImage: "calendar") }
                .tag(AppTab.planning)
            NavigationStack { LieuxView() }
                .tabItem { Label("Lieux", systemImage: "mappin.and.ellipse") }
                .tag(AppTab.lieux)
            NavigationStack { StatsView() }
                .tabItem { Label("Statistiques", systemImage: "chart.bar") }
                .tag(AppTab.stats)
            NavigationStack { OutilsView(searchCall: searchCall) }
                .tabItem { Label("Outils", systemImage: "square.grid.2x2") }
                .tag(AppTab.outils)
        }
    }
}

/// Écran d'une fonction ouvert par son rappel.
private struct OpenedModuleSheet: View {
    @Environment(\.dismiss) private var dismiss
    let moduleID: String

    var body: some View {
        NavigationStack {
            ModuleScreenHost(moduleID: moduleID)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                }
        }
        .pltTheme()
    }
}

/// Import ouvert depuis l'extérieur : par-dessus tout, avec de quoi refermer.
private struct SharedPlanningSheet: View {
    @Environment(\.dismiss) private var dismiss
    let pages: [UIImage]
    let sheets: [SpreadsheetSheet]?
    let text: String?

    var body: some View {
        NavigationStack {
            Group {
                if let text = text {
                    EchShareImportView(received: text)
                } else {
                    PlanningImportView(pages: pages, sheets: sheets)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
            }
        }
        .pltTheme()
    }
}
