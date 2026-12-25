import SwiftUI

/// Un écran fabriqué seulement quand on l'ouvre. Sans ça, le lien le prépare à chaque dessin, accès GPS compris.
struct PLTLazyScreen<Screen: View>: View {
    private let screen: () -> Screen

    init(@ViewBuilder _ screen: @escaping () -> Screen) {
        self.screen = screen
    }

    var body: some View { screen() }
}
