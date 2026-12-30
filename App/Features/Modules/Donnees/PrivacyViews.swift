import SwiftUI

/// Écran `privacy_shield` : qui peut voir mes heures ? Le verrouillage (biometric_lock) et le masquage, un seul interrupteur chacun.
@MainActor
struct PrivacyShieldView: View {
    @AppStorage(SecurityKeys.hideInSwitcher) private var hidesInSwitcher: Bool = true
    @AppStorage(SecurityKeys.hideOnCapture) private var hidesOnCapture: Bool = true
    @AppStorage(SecurityKeys.lockOn) private var isLocked: Bool = false
    @AppStorage(SecurityKeys.lockDelay) private var delay: Int = 0
    @State private var isAvailable: Bool = true
    @State private var isTesting: Bool = false
    @State private var message: String? = nil
    @State private var failed: Bool = false

    var body: some View {
        PLTHeroScreen(title: "Confidentialité") {
            PadlockDrawing(isLocked: isLocked && isAvailable) { toggleLock() }
                .disabled(isTesting || !isAvailable)
            ToolHeadline(isLocked && isAvailable ? "L'app est verrouillée quand tu pars" : "L'app s'ouvre sans rien demander")
        } content: {
            if !isAvailable {
                PLTBanner(kind: .warning, title: "Ton iPhone n'a pas de code",
                          message: "Ajoute-en un dans Réglages pour verrouiller l'app.")
            }
            if let message = message {
                PLTBanner(kind: .error, title: "Rien n'a changé", message: message)
            }
            PLTCard {
                Toggle("Verrouiller l'app", isOn: Binding<Bool>(get: { isLocked && isAvailable }, set: { (_: Bool) in toggleLock() }))
                    .frame(minHeight: 44)
                    .disabled(isTesting || !isAvailable)
                if isLocked && isAvailable {
                    PLTPickerRow("Verrouiller", selection: $delay) {
                        ForEach(LockPolicy.delays, id: \.self) { (value: Int) in
                            Text(LockPolicy.title(delay: value)).tag(value)
                        }
                    }
                }
            }
            .id("biometric_lock")
            if isLocked { DOMention(text: "Tes raccourcis Siri marchent sans déverrouiller l'app.") }
            PLTCard {
                Toggle("Masquer dans le sélecteur d'apps", isOn: $hidesInSwitcher)
                    .frame(minHeight: 44)
                Toggle("Masquer en enregistrement d'écran", isOn: $hidesOnCapture)
                    .frame(minHeight: 44)
            }
            DOMention(text: "Une capture d'écran simple n'est pas masquée.")
            DOMention(text: "Adresses et trajets passent par Apple Plans.")
            if failed {
                PLTBanner(kind: .error, title: "Le mode démo n'a pas pu démarrer", message: "Ferme puis rouvre l'app et réessaie.")
            }
            DOMention(text: "Mode démo : exemples inventés", detail: "Tes données et la détection ne changent pas.")
        } bar: {
            Button("Lancer le mode démo") { failed = !DemoStage.enter() }
                .buttonStyle(.pltPrimary)
        }
        .onAppear { isAvailable = DeviceAuth.isAvailable }
    }

    /// Un essai réussi est exigé dans les deux sens : on n'active jamais un verrou que tu ne sais pas ouvrir.
    private func toggleLock() {
        message = nil
        isTesting = true
        let target: Bool = !isLocked
        Task { @MainActor in
            let outcome: DeviceAuth.Outcome = await DeviceAuth.ask(reason: target ? "Vérifions que tu peux rouvrir l'app." : "Confirme pour enlever le verrouillage.")
            isTesting = false
            switch outcome {
            case .success: isLocked = target
            case .unavailable: isAvailable = false
            case .refused: message = "Je n'ai pas pu te reconnaître. Réessaie."
            }
        }
    }
}
