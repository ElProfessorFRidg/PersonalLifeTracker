import SwiftUI

/// Une carte de couleur, avec son nom en haut : c'est ce qui dépasse quand elles sont empilées.
struct WalletCardFace: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    static let height: CGFloat = 176
    /// Ce qui reste visible sous la carte d'après.
    static let band: CGFloat = 64
    let card: WalletCard

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Spacing.s) {
                Text(card.name)
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Image(systemName: card.kind.isSquare ? "qrcode" : "barcode").font(.title3).accessibilityHidden(true)
            }
            .frame(minHeight: WalletCardFace.band)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, Theme.Spacing.m)
        .frame(maxWidth: .infinity, minHeight: typeSize.isAccessibilitySize ? 0 : WalletCardFace.height, alignment: .top)
        .background { WalletCardPaint(card: card) }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1) }
        .shadow(color: .black.opacity(0.25), radius: 6, y: -2)
    }
}

/// Le fond : la couleur de la carte et deux grands ronds, placés selon son nom. Chaque carte a les siens.
struct WalletCardPaint: View {
    let card: WalletCard

    private var seed: Int { return card.name.unicodeScalars.reduce(7) { ($0 * 31 + Int($1.value)) % 997 } }

    var body: some View {
        let hue: Color = Color(hex: WalletCards.colors[abs(card.color) % WalletCards.colors.count])
        let shift: CGFloat = CGFloat(seed % 60) / 100
        return hue.overlay {
            GeometryReader { (geometry: GeometryProxy) in
                let width: CGFloat = geometry.size.width
                let height: CGFloat = geometry.size.height
                Circle().fill(Color.black.opacity(0.14))
                    .frame(width: width * 0.9, height: width * 0.9)
                    .position(x: width * (0.35 + shift), y: height * 1.15)
                Circle().fill(Color.black.opacity(0.12))
                    .frame(width: width * 0.55, height: width * 0.55)
                    .position(x: width * (0.9 - shift), y: height * 1.05)
            }
        }
        .accessibilityHidden(true)
    }
}

/// La carte se retourne et montre son code.
struct WalletFlip: View {
    let card: WalletCard

    var body: some View {
        PLTGrow { (turned: Double) in
            ZStack {
                WalletCodePlate(card: card).modifier(FlipSide(turned: turned, isBack: true))
                WalletCardPaint(card: card)
                    .overlay(alignment: .topLeading) {
                        Text(card.name).font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(Color.white).padding(Theme.Spacing.m)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
                    .modifier(FlipSide(turned: turned, isBack: false))
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Une face visible sur sa moitié du tour. Animable : elle change pile au milieu.
private struct FlipSide: ViewModifier, Animatable {
    var turned: Double
    let isBack: Bool

    var animatableData: Double {
        get { return turned }
        set { turned = newValue }
    }

    func body(content: Content) -> some View {
        content
            .opacity((turned >= 0.5) == isBack ? 1 : 0)
            .rotation3DEffect(.degrees(isBack ? turned * 180 - 180 : turned * 180), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
    }
}
