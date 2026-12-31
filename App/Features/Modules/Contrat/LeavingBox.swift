import SwiftUI

/// Le carton du dernier jour : chaque papier récupéré tombe dedans. Tout y est, il se ferme et se scotche.
struct LeavingBox: View {
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    let checked: Set<String>

    private static let width: CGFloat = 210
    private static let height: CGFloat = 112
    private static let rise: CGFloat = 104

    private struct Thing {
        let id: String
        let symbol: String
        let tone: PLTTone
        /// Depuis le milieu du carton.
        let x: CGFloat
        let lift: CGFloat
        let angle: Double
    }

    private static let things: [Thing] = [
        Thing(id: "certificat", symbol: "doc.text.fill", tone: .work, x: -72, lift: 40, angle: -13),
        Thing(id: "fiche_paie", symbol: "eurosign.square.fill", tone: .errand, x: -46, lift: 56, angle: 6),
        Thing(id: "france_travail", symbol: "building.columns.fill", tone: .study, x: -20, lift: 38, angle: -5),
        Thing(id: "solde", symbol: "banknote.fill", tone: .accent, x: 4, lift: 60, angle: 9),
        Thing(id: "conges", symbol: "sun.max.fill", tone: .errand, x: 30, lift: 40, angle: -8),
        Thing(id: "export", symbol: "clock.fill", tone: .work, x: 54, lift: 56, angle: 12),
        Thing(id: "materiel", symbol: "key.fill", tone: .study, x: 78, lift: 36, angle: 16)
    ]

    private var isFull: Bool { return LeavingBox.things.allSatisfy { checked.contains($0.id) } }
    private var cardboard: Color { return Color(hex: scheme == .dark ? 0xB98A5A : 0xD3A671) }
    private var inside: Color { return Color(hex: scheme == .dark ? 0x7C5A38 : 0x9E7549) }

    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(inside)
                .frame(width: LeavingBox.width - 8, height: LeavingBox.height)
            ForEach(LeavingBox.things, id: \.id) { (thing: Thing) in paper(thing) }
            front
            flap(leading: true)
            flap(leading: false)
            tape
        }
        .frame(width: LeavingBox.width + 104, height: LeavingBox.height + LeavingBox.rise, alignment: .bottom)
        .clipped()
        .accessibilityHidden(true)
    }

    private func paper(_ thing: Thing) -> some View {
        let isIn: Bool = checked.contains(thing.id)
        let y: CGFloat = isFull ? -LeavingBox.height + 70 : (isIn ? -LeavingBox.height + 58 - thing.lift : -LeavingBox.height - LeavingBox.rise - 70)
        return Image(systemName: thing.symbol)
            .font(.title3.weight(.semibold))
            .foregroundStyle(thing.tone.color(palette))
            .frame(width: 44, height: 58, alignment: .top)
            .padding(.top, 9)
            .background(palette.surfaceRaised, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.separator, lineWidth: 1) }
            .rotationEffect(.degrees(isIn ? thing.angle : thing.angle * -4))
            .offset(x: isFull ? thing.x * 0.82 : thing.x, y: y)
            .pltAnimation(isFull ? .easeIn(duration: 0.3) : .spring(duration: 0.6, bounce: 0.35), value: checked)
    }

    private var front: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(cardboard)
            .frame(width: LeavingBox.width, height: LeavingBox.height)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "arrow.up.square").font(.title3.weight(.bold)).foregroundStyle(Color.black.opacity(0.35)).padding(10)
            }
            .overlay { Capsule().fill(Color.black.opacity(0.22)).frame(width: 44, height: 12).offset(y: 4) }
            .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.black.opacity(0.12), lineWidth: 1) }
    }

    /// Ouvert, le rabat pend vers l'extérieur. Fermé, il couvre sa moitié.
    private func flap(leading: Bool) -> some View {
        let angle: Double = isFull ? 0 : (leading ? -142 : 142)
        return RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(cardboard)
            .overlay { RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color.black.opacity(0.1)) }
            .frame(width: LeavingBox.width / 2, height: 9)
            // Ouvert, il part vers le fond : il paraît plus court.
            .scaleEffect(x: isFull ? 1 : 0.6, anchor: leading ? .leading : .trailing)
            .rotationEffect(.degrees(angle), anchor: leading ? .leading : .trailing)
            .offset(x: (leading ? -1 : 1) * LeavingBox.width / 4, y: -LeavingBox.height + 4)
            .pltAnimation(.spring(duration: 0.5, bounce: 0.2).delay(isFull ? (leading ? 0.3 : 0.42) : 0), value: isFull)
    }

    private var tape: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(Color(hex: 0xEBD9B4).opacity(0.95))
            .frame(width: 40, height: 34)
            .scaleEffect(y: isFull ? 1 : 0, anchor: .top)
            .offset(y: -LeavingBox.height + 30)
            .pltAnimation(.easeOut(duration: 0.25).delay(isFull ? 0.75 : 0), value: isFull)
    }
}
