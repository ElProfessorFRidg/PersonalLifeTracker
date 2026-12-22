import SwiftUI

/// Étape 4 : les notifications. « Plus tard » en haut passe l'étape.
struct OnboardingNotificationsStep: View {
    let permissions: PermissionRequester
    let onContinue: () -> Void

    @State private var isAsking: Bool = false

    var body: some View {
        page
            .task { await permissions.refreshNotifications() }
    }

    @ViewBuilder
    private var page: some View {
        switch permissions.notifications {
        case .notDetermined:
            OnboardingPage(symbol: "bell.badge.fill", title: "Je te préviens ?", lead: "6 par jour maximum, silence la nuit.",
                           actionTitle: isAsking ? "Demande en cours..." : "Continuer", isActionEnabled: !isAsking, action: { ask() })
        case .authorized:
            OnboardingPage(symbol: "checkmark", kind: .ok, title: "Notifications autorisées", actionTitle: "Continuer", action: onContinue)
        case .denied:
            OnboardingPage(symbol: "bell.slash.fill", kind: .warning, title: "Notifications refusées",
                           lead: "Les questions s'afficheront sur l'accueil.",
                           actionTitle: "Ouvrir Réglages", action: { permissions.openSystemSettings() })
        }
    }

    private func ask() {
        isAsking = true
        Task { @MainActor in
            await permissions.requestNotifications()
            isAsking = false
        }
    }
}
