import SwiftUI

/// Écran `privacy_shield` : qui peut voir mes heures par-dessus mon épaule ?
@MainActor
struct PrivacyShieldView: View {
    @Environment(\.palette) private var palette
    @AppStorage(SecurityKeys.hideInSwitcher) private var hidesInSwitcher: Bool = true
    @AppStorage(SecurityKeys.hideOnCapture) private var hidesOnCapture: Bool = true
    @State private var failed: Bool = false

    var body: some View {
        PLTScreen(title: "Confidentialité") {
            PLTCard {
                Text("Montrer l'app sans montrer ta vie")
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                Text("Le mode démo remplace tes lieux, tes heures et tes montants par des exemples inventés. Tes vraies données ne bougent pas, et la détection continue. Il s'arrête quand tu le quittes ou quand l'app se ferme.")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                Button("Lancer le mode démo") { failed = !DemoStage.enter() }
                    .buttonStyle(.pltPrimary)
            }
            if failed {
                PLTBanner(kind: .error, title: "Le mode démo n'a pas pu démarrer", message: "Ferme puis rouvre l'app et réessaie.")
            }
            PLTCard {
                Toggle("Cacher l'app dans le sélecteur d'apps", isOn: $hidesInSwitcher)
                    .tint(palette.accent)
                    .frame(minHeight: 44)
                Toggle("Masquer pendant un enregistrement ou une recopie d'écran", isOn: $hidesOnCapture)
                    .tint(palette.accent)
                    .frame(minHeight: 44)
            }
            Text("iOS ne me permet pas d'empêcher une capture d'écran simple. Pendant un enregistrement, tous les textes sont remplacés par des blocs gris, et tu peux tout remontrer en un tap.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
    }
}

/// Écran `biometric_lock` : verrouiller l'app sans jamais s'enfermer dehors.
@MainActor
struct BiometricLockView: View {
    @Environment(\.palette) private var palette
    @AppStorage(SecurityKeys.lockOn) private var isOn: Bool = false
    @AppStorage(SecurityKeys.lockDelay) private var delay: Int = 0
    @State private var isAvailable: Bool = true
    @State private var isTesting: Bool = false
    @State private var message: String? = nil

    var body: some View {
        PLTScreen(title: "Verrouillage") {
            if !isAvailable {
                PLTBanner(kind: .warning, title: "Ton iPhone n'a pas de code",
                          message: "Ajoute un code dans Réglages iOS, puis reviens. Sans code, je ne verrouille rien : tu risquerais de rester dehors.")
            }
            if let message = message {
                PLTBanner(kind: .error, title: "Rien n'a changé", message: message)
            }
            PLTCard {
                Text(isOn && isAvailable ? "L'app est verrouillée quand tu pars" : "L'app s'ouvre sans rien demander")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                Button(isOn ? "Désactiver le verrouillage" : "Activer le verrouillage") { toggle() }
                    .buttonStyle(.pltPrimary)
                    .disabled(isTesting || !isAvailable)
            }
            if isOn {
                PLTCard {
                    Picker("Verrouiller", selection: $delay) {
                        ForEach(LockPolicy.delays, id: \.self) { (value: Int) in
                            Text(LockPolicy.title(delay: value)).tag(value)
                        }
                    }
                    .frame(minHeight: 44)
                }
            }
            Text("Face ID ou Touch ID d'abord, puis le code de ton iPhone si ça ne marche pas. Tes raccourcis Siri continuent de marcher sans déverrouiller l'app.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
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
            case .success: isOn = target
            case .unavailable: isAvailable = false
            case .refused: message = "Je n'ai pas pu te reconnaître. Réessaie."
            }
        }
    }
}
