import CoreLocation
import Observation
import UIKit

/// Les deux fenêtres de localisation d'iOS, une par toucher : jamais enchaînées, jamais au simple affichage d'un écran.
@MainActor
@Observable
final class LocationPrompt {
    private(set) var isAsking: Bool = false
    private(set) var isPrecise: Bool = true
    private(set) var hasAskedAlways: Bool = false

    @ObservationIgnored private let manager: CLLocationManager = CLLocationManager()
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
        refresh()
    }

    /// À relire au retour des réglages iOS. Ne demande rien.
    func refresh() {
        if isAsking { return }
        isPrecise = manager.accuracyAuthorization == .fullAccuracy
        hasAskedAlways = defaults.bool(forKey: OnboardingFlow.alwaysAskedKey)
    }

    /// Fenêtre « Lorsque l'app est active ». Renvoie l'état après la réponse.
    func askWhenInUse() async -> LocationAccessLevel {
        guard !isAsking, manager.authorizationStatus == .notDetermined else { return level }
        defaults.set(false, forKey: OnboardingFlow.alwaysAskedKey)
        await waitForAnswer { manager.requestWhenInUseAuthorization() }
        return level
    }

    /// Fenêtre « Toujours autoriser », qu'iOS ne montre qu'une fois.
    func askAlways() async -> LocationAccessLevel {
        guard !isAsking, manager.authorizationStatus == .authorizedWhenInUse else { return level }
        // Noté avant la demande : iOS peut fermer l'app juste après.
        defaults.set(true, forKey: OnboardingFlow.alwaysAskedKey)
        await waitForAnswer { manager.requestAlwaysAuthorization() }
        return level
    }

    private var level: LocationAccessLevel {
        return PermissionRequester.level(for: manager.authorizationStatus)
    }

    private func waitForAnswer(_ show: () -> Void) async {
        isAsking = true
        let before: CLAuthorizationStatus = manager.authorizationStatus
        var watcher: PromptWatcher = PromptWatcher()
        show()
        while !watcher.isOver(hasAnswer: manager.authorizationStatus != before,
                              isAppActive: UIApplication.shared.applicationState == .active) {
            try? await Task.sleep(nanoseconds: UInt64(PromptWatcher.stepSeconds * 1_000_000_000))
        }
        isAsking = false
        refresh()
    }
}
