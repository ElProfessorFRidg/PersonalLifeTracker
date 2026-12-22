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
                })
            }
        }
        .overlay(alignment: .bottom) {
            UndoToastView()
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.bottom, 64 + undoCenter.barHeight)
        }
        .environment(undoCenter)
        .modifier(SaveFailureAlert())
        .modifier(SecurityOverlay())
        .pltTheme()
        .onChange(of: settings.hasCompletedOnboarding, initial: true) { (_: Bool, isDone: Bool) in
            if isDone { modules.enableRecommendedOnce() }
        }
        .onChange(of: modules.isActive("place_discovery"), initial: true) { _, _ in
            geofence.discovery.refresh()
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
    @Environment(GeofenceService.self) private var geofence
    @Query private var places: [Place]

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
            .onReceive(NotificationCenter.default.publisher(for: PendingCorrectionStore.changed)) { _ in
                showPendingCorrection()
            }
    }

    /// « Corriger » dans une notification : la session s'ouvre depuis l'Accueil.
    private func showPendingCorrection() {
        if PendingCorrectionStore().sessionUID != nil { selection = .accueil }
    }

    private var tabs: some View {
        TabView(selection: $selection) {
            NavigationStack { AccueilView(onReviewPlaces: { selection = .lieux }) }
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
            NavigationStack { OutilsView() }
                .tabItem { Label("Outils", systemImage: "square.grid.2x2") }
                .tag(AppTab.outils)
        }
    }
}
