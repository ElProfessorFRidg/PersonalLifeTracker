import SwiftUI

/// Les notifications. La fenêtre d'iOS ne s'ouvre qu'avec le bouton, passer reste toujours possible.
struct OnboardingNotificationsStep: View {
    @Environment(\.scenePhase) private var scenePhase
    let permissions: PermissionRequester
    let onContinue: () -> Void

    @State private var isAsking: Bool = false

    var body: some View {
        page
            .task { await permissions.refreshNotifications() }
            .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
                if phase == .active { Task { @MainActor in await permissions.refreshNotifications() } }
            }
    }

    @ViewBuilder
    private var page: some View {
        switch permissions.notifications {
        case .notDetermined:
            OnboardingPage(symbol: "bell.badge.fill", title: "Je te préviens ?",
                           lead: "Quand une session démarre ou s'arrête : 6 par jour au plus, silence la nuit.",
                           actionTitle: isAsking ? "Demande en cours..." : "Autoriser les notifications",
                           isActionEnabled: !isAsking, asksSystem: true,
                           secondary: OnboardingSecondary(title: "Plus tard", action: onContinue), action: { ask() })
        case .authorized:
            OnboardingPage(symbol: "checkmark", kind: .ok, title: "Notifications autorisées", actionTitle: "Continuer", action: onContinue)
        case .denied:
            OnboardingPage(symbol: "bell.slash.fill", kind: .warning, title: "Notifications refusées",
                           lead: "Les questions s'afficheront sur l'accueil.", actionTitle: "Réglages de l'iPhone",
                           secondary: OnboardingSecondary(title: "Continuer sans", action: onContinue),
                           action: { permissions.openSystemSettings() })
        }
    }

    private func ask() {
        if isAsking { return }
        isAsking = true
        Task { @MainActor in
            await permissions.requestNotifications()
            isAsking = false
            if permissions.notifications == .authorized { await advance() }
        }
    }

    /// L'écran montre que c'est bon, puis avance seul. Sans effet si tu as déjà changé d'écran (OnboardingFlow.advancing).
    private func advance() async {
        try? await Task.sleep(nanoseconds: 900_000_000)
        onContinue()
    }
}
