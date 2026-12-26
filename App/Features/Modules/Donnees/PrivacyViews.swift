import SwiftUI

/// Écran `privacy_shield` : qui peut voir mes heures par-dessus mon épaule ?
@MainActor
struct PrivacyShieldView: View {
    @Environment(ModuleStore.self) private var modules
    @AppStorage(SecurityKeys.hideInSwitcher) private var hidesInSwitcher: Bool = true
    @AppStorage(SecurityKeys.hideOnCapture) private var hidesOnCapture: Bool = true
    @State private var failed: Bool = false

    var body: some View {
        PLTHeroScreen(title: "Confidentialité") {
            ToolHeadline(status)
        } content: {
            if !modules.isActive("privacy_shield") {
                PLTBanner(kind: .warning, title: "Le masquage est coupé", actionTitle: "L'activer",
                          action: { modules.setEnabled("privacy_shield", true) })
            }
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
    }

    private var status: String {
        if hidesInSwitcher && hidesOnCapture { return "Tes heures sont masquées" }
        return hidesInSwitcher || hidesOnCapture ? "Masquées en partie" : "Rien n'est masqué"
    }
}

/// Écran `biometric_lock` : verrouiller l'app sans jamais s'enfermer dehors.
@MainActor
struct BiometricLockView: View {
    @Environment(ModuleStore.self) private var modules
    @AppStorage(SecurityKeys.lockOn) private var isOn: Bool = false
    @AppStorage(SecurityKeys.lockDelay) private var delay: Int = 0
    @State private var isAvailable: Bool = true
    @State private var isTesting: Bool = false
    @State private var message: String? = nil

    var body: some View {
        PLTHeroScreen(title: "Verrouillage") {
            PadlockDrawing(isLocked: isOn && isAvailable && modules.isActive("biometric_lock")) { toggle() }
                .disabled(isTesting || !isAvailable)
            ToolHeadline(isOn && isAvailable ? "L'app est verrouillée quand tu pars" : "L'app s'ouvre sans rien demander")
        } content: {
            if !isAvailable {
                PLTBanner(kind: .warning, title: "Ton iPhone n'a pas de code",
                          message: "Ajoute-en un dans Réglages pour verrouiller l'app.")
            }
            if isOn && !modules.isActive("biometric_lock") {
                PLTBanner(kind: .warning, title: "Le verrouillage est coupé", actionTitle: "L'activer",
                          action: { modules.setEnabled("biometric_lock", true) })
            }
            if let message = message {
                PLTBanner(kind: .error, title: "Rien n'a changé", message: message)
            }
            if isOn {
                PLTCard {
                    PLTPickerRow("Verrouiller", selection: $delay) {
                        ForEach(LockPolicy.delays, id: \.self) { (value: Int) in
                            Text(LockPolicy.title(delay: value)).tag(value)
                        }
                    }
                }
            }
            DOMention(text: "Tes raccourcis Siri marchent sans déverrouiller l'app.")
        } bar: {
            Button(isOn ? "Désactiver le verrouillage" : "Activer le verrouillage") { toggle() }
                .buttonStyle(.pltPrimary)
                .disabled(isTesting || !isAvailable)
        }
        .onAppear { isAvailable = DeviceAuth.isAvailable }
    }

    /// Un essai réussi est exigé dans les deux sens : on n'active jamais un verrou que tu ne sais pas ouvrir.
    private func toggle() {
        message = nil
        isTesting = true
        let target: Bool = !isOn
        Task { @MainActor in
            let outcome: DeviceAuth.Outcome = await DeviceAuth.ask(reason: target ? "Vérifions que tu peux rouvrir l'app." : "Confirme pour enlever le verrouillage.")
            isTesting = false
            switch outcome {
            case .success:
                isOn = target
                if target { modules.setEnabled("biometric_lock", true) }
            case .unavailable: isAvailable = false
            case .refused: message = "Je n'ai pas pu te reconnaître. Réessaie."
            }
        }
    }
}
