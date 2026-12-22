import SwiftUI

/// Étape 3 : la localisation dans ses quatre états. Seul « Toujours » valide l'étape, « Plus tard » en haut la passe.
struct OnboardingLocationStep: View {
    let permissions: PermissionRequester
    let onContinue: () -> Void

    @State private var isAsking: Bool = false

    var body: some View {
        let level: LocationAccessLevel = permissions.location
        OnboardingPage(symbol: level.symbole, kind: kind(level), title: title(level), lead: lead(level),
                       actionTitle: isAsking ? "Demande en cours..." : (level.bouton ?? "Continuer"),
                       isActionEnabled: !isAsking, action: { act(level) })
    }

    private func act(_ level: LocationAccessLevel) {
        switch level {
        case .always: onContinue()
        case .notDetermined: ask()
        case .whenInUse, .denied, .restricted: permissions.openSystemSettings()
        }
    }

    private func ask() {
        isAsking = true
        Task { @MainActor in
            await permissions.requestLocationAccess()
            isAsking = false
        }
    }

    private func kind(_ level: LocationAccessLevel) -> OnboardingHero.Kind {
        switch level {
        case .always: return .ok
        case .notDetermined: return .accent
        case .whenInUse: return .warning
        case .denied, .restricted: return .error
        }
    }

    private func title(_ level: LocationAccessLevel) -> String {
        switch level {
        case .always: return "Localisation autorisée"
        case .notDetermined: return "Je note tes arrivées ?"
        case .whenInUse: return "Seulement app ouverte"
        case .denied, .restricted: return "Localisation refusée"
        }
    }

    private func lead(_ level: LocationAccessLevel) -> String? {
        return level == .notDetermined ? "Choisis « Toujours autoriser » quand iOS le propose." : level.consequence
    }
}
