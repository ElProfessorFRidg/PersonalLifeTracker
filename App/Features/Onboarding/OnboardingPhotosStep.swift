import SwiftUI

/// Étape 5 (seulement si planning_ocr est activé) : explication seule. L'accès aux photos sera demandé à l'import.
struct OnboardingPhotosStep: View {
    let onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            OnboardingHero(symbol: "photo.on.rectangle.angled")
            OnboardingTitle(title: "Ton planning en photo",
                            lead: "Lue sur ton iPhone, jamais envoyée. L'accès aux photos sera demandé au premier import.")
            Button("Continuer", action: onContinue)
                .buttonStyle(.pltPrimary)
        }
    }
}
