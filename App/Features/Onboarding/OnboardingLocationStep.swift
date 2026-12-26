import SwiftUI

/// La localisation, une question par écran : d'abord app ouverte, ensuite « Toujours ». Passer reste toujours possible.
struct OnboardingLocationStep: View {
    @Environment(\.scenePhase) private var scenePhase
    let permissions: PermissionRequester
    let onContinue: () -> Void

    @State private var prompt: LocationPrompt = LocationPrompt()

    private var stage: LocationStage {
        return OnboardingFlow.locationStage(permissions.location, hasAskedAlways: prompt.hasAskedAlways, isPrecise: prompt.isPrecise)
    }

    var body: some View {
        page(stage)
            .onAppear { prompt.refresh() }
            .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
                if phase == .active { prompt.refresh() }
            }
    }

    @ViewBuilder
    private func page(_ stage: LocationStage) -> some View {
        switch stage {
        case .ask:
            OnboardingPage(symbol: "location.fill", title: "Je note tes arrivées ?",
                           lead: "Ta position sert à savoir quand tu arrives et quand tu pars.",
                           actionTitle: prompt.isAsking ? "Demande en cours..." : "Autoriser la localisation",
                           isActionEnabled: !prompt.isAsking, asksSystem: true, secondary: skip("Plus tard"),
                           action: { ask() })
        case .askAlways:
            OnboardingPage(symbol: "location.fill", title: "Même quand l'app est fermée ?",
                           lead: "Avec « Toujours », je note tes heures sans que tu ouvres l'app.",
                           actionTitle: prompt.isAsking ? "Demande en cours..." : "Passer à « Toujours »",
                           isActionEnabled: !prompt.isAsking, asksSystem: true, secondary: skip("Plus tard"),
                           action: { ask() })
        case .limited:
            settingsPage(symbol: "location.fill", kind: .warning, title: "Seulement app ouverte", lead: permissions.location.consequence)
        case .refused:
            settingsPage(symbol: "location.slash.fill", kind: .error, title: "Localisation refusée", lead: permissions.location.consequence)
        case .approximate:
            settingsPage(symbol: "location.fill", kind: .warning, title: "Position approximative",
                         lead: "Active « Position exacte », sinon je ne reconnais pas tes lieux.")
        case .ready:
            OnboardingPage(symbol: "checkmark", kind: .ok, title: "Localisation autorisée", actionTitle: "Continuer", action: onContinue)
        }
    }

    private func settingsPage(symbol: String, kind: OnboardingHero.Kind, title: String, lead: String?) -> some View {
        OnboardingPage(symbol: symbol, kind: kind, title: title, lead: lead, actionTitle: "Réglages de l'iPhone",
                       secondary: skip("Continuer sans"), action: { permissions.openSystemSettings() })
    }

    private func skip(_ title: String) -> OnboardingSecondary {
        return OnboardingSecondary(title: title, action: onContinue)
    }

    private func ask() {
        let asksAlways: Bool = stage == .askAlways
        Task { @MainActor in
            let level: LocationAccessLevel = asksAlways ? await prompt.askAlways() : await prompt.askWhenInUse()
            if level == .always && prompt.isPrecise { await advance() }
        }
    }

    /// L'écran montre que c'est bon, puis avance seul. Sans effet si tu as déjà changé d'écran (OnboardingFlow.advancing).
    private func advance() async {
        try? await Task.sleep(nanoseconds: 900_000_000)
        onContinue()
    }
}
