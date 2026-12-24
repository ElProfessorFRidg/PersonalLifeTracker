import SwiftUI
import SwiftData

/// Onboarding (design/SCREENS.md) : une pile d'écrans, donc le bouton Retour et le glissement du bord à chaque étape.
/// La pile est gardée : si iOS ferme l'app en route, on reprend au même endroit. Appelle `onDone` à la fin.
struct OnboardingView: View {
    let onDone: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ModuleStore.self) private var modules
    @Environment(GeofenceService.self) private var geofence: GeofenceService?

    @State private var path: [OnboardingRoute]
    @State private var permissions: PermissionRequester = PermissionRequester()

    init(onDone: @escaping () -> Void) {
        self.onDone = onDone
        let saved: Data? = UserDefaults.standard.data(forKey: OnboardingFlow.pathKey)
        _path = State(initialValue: OnboardingFlow.restored(from: saved))
    }

    var body: some View {
        NavigationStack(path: $path) {
            screen(OnboardingRoute.start)
                .navigationDestination(for: OnboardingRoute.self) { (route: OnboardingRoute) in
                    screen(route)
                }
        }
        .task { await permissions.refreshNotifications() }
        .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
            if phase == .active { Task { @MainActor in await permissions.refreshNotifications() } }
        }
        .onChange(of: path) { (_: [OnboardingRoute], new: [OnboardingRoute]) in
            let settled: [OnboardingRoute] = OnboardingFlow.settled(new, enabledModules: modules.enabledIDs)
            if settled != new { path = settled }
            UserDefaults.standard.set(OnboardingFlow.encoded(settled), forKey: OnboardingFlow.pathKey)
        }
    }

    // MARK: Un écran

    private func screen(_ route: OnboardingRoute) -> some View {
        content(route)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { progress(route) }
            }
            .toolbarBackground(palette.background, for: .navigationBar)
    }

    /// Pas de numéro pendant une correction depuis le récap.
    @ViewBuilder
    private func progress(_ route: OnboardingRoute) -> some View {
        if !route.isDetour, let position = OnboardingFlow.position(of: route.step, enabledModules: modules.enabledIDs) {
            OnboardingProgressBar(number: position.number, total: position.total)
        }
    }

    @ViewBuilder
    private func content(_ route: OnboardingRoute) -> some View {
        if let slot = route.place {
            OnboardingPlacePage(slot: slot, permissions: permissions, onDone: { advance(route) })
        } else {
            step(route)
        }
    }

    @ViewBuilder
    private func step(_ route: OnboardingRoute) -> some View {
        switch route.step {
        case .welcome:
            OnboardingWelcomeStep(onContinue: { advance(route) })
        case .modules:
            OnboardingModulesStep(onContinue: { advance(route) })
        case .location:
            OnboardingLocationStep(permissions: permissions, onContinue: { advance(route) })
        case .home:
            OnboardingPlacePage(slot: .home, permissions: permissions, onDone: { advance(route) })
        case .places:
            OnboardingPlacesStep(onOpen: { (slot: OnboardingPlaceSlot) in path = OnboardingFlow.opening(slot, in: path) },
                                 onContinue: { advance(route) })
        case .planningName:
            OnboardingPlanningNameStep(onContinue: { advance(route) })
        case .notifications:
            OnboardingNotificationsStep(permissions: permissions, onContinue: { advance(route) })
        case .ready:
            OnboardingReadyStep(permissions: permissions,
                                goTo: { (target: OnboardingStep) in path = OnboardingFlow.detour(path, to: target) },
                                onDone: { finish() })
        }
    }

    // MARK: Navigation

    private func advance(_ route: OnboardingRoute) {
        let next: [OnboardingRoute] = OnboardingFlow.advancing(path, from: route, enabledModules: modules.enabledIDs)
        if next != path { path = next }
    }

    private func finish() {
        UserDefaults.standard.removeObject(forKey: OnboardingFlow.pathKey)
        for slot in OnboardingPlaceSlot.allCases { UserDefaults.standard.removeObject(forKey: OnboardingPlacePage.draftKey(slot)) }
        geofence?.refreshMonitoredPlaces()
        onDone()
    }
}
