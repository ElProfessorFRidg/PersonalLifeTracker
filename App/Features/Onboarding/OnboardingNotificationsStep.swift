import SwiftUI

/// Étape 4 : explication avant la fenêtre iOS, puis résultat. Ne bloque jamais.
struct OnboardingNotificationsStep: View {
    let permissions: PermissionRequester
    let onContinue: () -> Void

    @State private var hasAsked: Bool = false
    @State private var isAsking: Bool = false

    private var showsResult: Bool {
        return hasAsked || permissions.notifications != .notDetermined
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            if showsResult {
                resultView
            } else {
                introView
            }
        }
        .task {
            await permissions.refreshNotifications()
        }
    }

    private var introView: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            OnboardingHero(symbol: "bell.badge.fill")
            OnboardingTitle(title: "Confirme tes heures en un tap",
                            lead: "6 notifications par jour maximum, silence la nuit.")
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
            await permissions.requestNotifications()
            isAsking = false
            hasAsked = true
        }
    }

    private var resultView: some View {
        let level: NotificationAccessLevel = permissions.notifications
        let granted: Bool = level == .authorized
        return VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            OnboardingHero(symbol: granted ? "checkmark" : "bell.slash.fill", kind: granted ? .ok : .warning)
            OnboardingTitle(title: granted ? "Notifications autorisées" : "Notifications coupées",
                            lead: granted ? nil : "Les questions s'afficheront sur l'accueil.")
            if !granted {
                Button("Ouvrir les réglages iOS") { permissions.openSystemSettings() }
                    .buttonStyle(.pltSecondary)
            }
            Button("Continuer", action: onContinue)
                .buttonStyle(.pltPrimary)
        }
    }
}
