import SwiftUI

/// Étape 5 (seulement si planning_ocr est activé) : l'accès aux photos sera demandé à l'import.
struct OnboardingPhotosStep: View {
    let onContinue: () -> Void

    var body: some View {
        OnboardingPage(symbol: "photo.on.rectangle.angled", title: "Ton planning en photo",
                       lead: "Lu sur ton iPhone, jamais envoyé.", actionTitle: "Continuer", action: onContinue)
    }
}
