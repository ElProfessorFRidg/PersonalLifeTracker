import SwiftUI

/// Ferme l'écran quand `isClosing` passe à vrai.
/// `dismiss` se lit ici, à part : lu par un écran qui contient des liens, il change à chaque écran ouvert,
/// redessine tout, recrée la destination, et l'app peut tourner en rond sans jamais finir.
private struct ScreenCloser: View {
    @Environment(\.dismiss) private var dismiss
    let isClosing: Bool

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .onChange(of: isClosing, initial: true) { (_: Bool, closing: Bool) in
                if closing { dismiss() }
            }
    }
}

extension View {
    func closesScreen(when isClosing: Bool) -> some View {
        return background(ScreenCloser(isClosing: isClosing))
    }
}
