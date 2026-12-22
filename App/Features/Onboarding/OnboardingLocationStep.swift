import SwiftUI

/// Étape 3 : explication avant la fenêtre iOS, puis résultat. Ne bloque jamais.
struct OnboardingLocationStep: View {
    let permissions: PermissionRequester
    let onContinue: () -> Void

    @State private var hasAsked: Bool = false
    @State private var isAsking: Bool = false

    private var showsResult: Bool {
        // Si l'accès est déjà décidé (retour en arrière, réglages iOS), on montre directement le résultat.
        return hasAsked || permissions.location != .notDetermined
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            if showsResult {
                resultView
            } else {
                introView
            }
        }
    }

    // MARK: Explication

    private var introView: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            OnboardingHero(symbol: "location.fill")
            OnboardingTitle(title: "Détecte tes arrivées",
                            lead: "Quand iOS le propose, choisis « Toujours autoriser » : sinon rien n'est noté app fermée.")
            Button(isAsking ? "Demande en cours..." : "Continuer") {
                ask()
            }
            .buttonStyle(.pltPrimary)
            .disabled(isAsking)
        }
    }

    private func ask() {
        isAsking = true
        Task { @MainActor in
            await permissions.requestLocationAccess()
            isAsking = false
            hasAsked = true
        }
    }

    // MARK: Résultat

    private var resultView: some View {
        let level: LocationAccessLevel = permissions.location
        return VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            OnboardingHero(symbol: heroSymbol(level), kind: heroKind(level))
            OnboardingTitle(title: resultTitle(level), lead: resultLead(level))
            if level != .always && level != .notDetermined {
                Button("Ouvrir les réglages iOS") { permissions.openSystemSettings() }
                    .buttonStyle(.pltSecondary)
            }
            Button("Continuer", action: onContinue)
                .buttonStyle(.pltPrimary)
        }
    }

    private func heroSymbol(_ level: LocationAccessLevel) -> String {
        switch level {
        case .always: return "checkmark"
        case .whenInUse: return "location.fill"
        case .notDetermined: return "location.slash.fill"
        case .denied, .restricted: return "location.slash.fill"
        }
    }

    private func heroKind(_ level: LocationAccessLevel) -> OnboardingHero.Kind {
        switch level {
        case .always: return .ok
        case .whenInUse: return .warning
        case .notDetermined: return .warning
        case .denied, .restricted: return .error
        }
    }

    private func resultTitle(_ level: LocationAccessLevel) -> String {
        switch level {
        case .always: return "Localisation autorisée"
        case .whenInUse: return "Je te vois seulement quand l'app est ouverte"
        case .notDetermined: return "Pas encore de réponse"
        case .denied, .restricted: return "Localisation refusée"
        }
    }

    private func resultLead(_ level: LocationAccessLevel) -> String? {
        switch level {
        case .always, .notDetermined: return nil
        case .whenInUse: return "Dans les réglages iOS : Position, puis « Toujours »."
        case .denied, .restricted: return "Tu lanceras tes sessions à la main."
        }
    }
}
