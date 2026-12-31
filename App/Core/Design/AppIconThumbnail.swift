import SwiftUI

/// Aperçu d'une icône d'app, avec les coins d'iOS et un liseré pour les icônes claires sur fond clair.
struct AppIconThumbnail: View {
    @Environment(\.palette) private var palette
    let name: String
    let side: CGFloat

    var body: some View {
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: side * 0.225, style: .continuous)
        Image(name)
            .resizable()
            .frame(width: side, height: side)
            .clipShape(shape)
            .overlay { shape.strokeBorder(palette.separator, lineWidth: 1) }
            .accessibilityHidden(true)
    }
}
