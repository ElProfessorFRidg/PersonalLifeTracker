import SwiftUI

/// Un mémo sur son papier collant. Le texte est sous une feuille : touche-la, elle se soulève.
struct MemoNote: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let memo: BLMemo
    let place: String
    let isHere: Bool
    let isShown: Bool
    let until: String?
    let toggle: () -> Void
    let done: () -> Void

    static let ink: Color = Color(hex: 0x2B2A26)
    private static let papers: [UInt32] = [0xFFE27A, 0xFFB7C9, 0xA9DCF5, 0xBFE8A8, 0xFFC98F]

    /// La même couleur et le même angle à chaque ouverture.
    private var seed: Int { return Int(memo.id.uuid.0) }
    private var paper: Color { return Color(hex: MemoNote.papers[seed % MemoNote.papers.count]) }
    private var isStill: Bool { return reducesMotion || reducesAnimations }

    var body: some View {
        Button(action: toggle) {
            ZStack {
                sheet { inside }
                sheet { cover }
                    .rotation3DEffect(.degrees(isShown && !isStill ? 150 : 0), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.35)
                    .opacity(isShown ? 0 : 1)
            }
            .animation(isStill ? nil : .easeInOut(duration: 0.42), value: isShown)
            .rotationEffect(.degrees(Double(seed % 5) - 2))
        }
        .buttonStyle(.pltTap)
        .zIndex(isShown ? 1 : 0)
        .sensoryFeedback(.selection, trigger: isShown)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isShown ? "\(place), \(memo.text)" : "\(place), mémo caché")
        .accessibilityHint(isShown ? "Cacher" : "Afficher")
        .accessibilityAddTraits(.isButton)
        .overlay(alignment: .bottomTrailing) { if isShown && memo.once { seen } }
    }

    private func sheet<Inside: View>(@ViewBuilder _ content: () -> Inside) -> some View {
        content()
            .foregroundStyle(MemoNote.ink)
            .padding(14)
            .padding(.top, 14)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 3, bottomTrailingRadius: 22, topTrailingRadius: 3)
                    .fill(paper)
                    .shadow(color: .black.opacity(0.28), radius: 6, y: 5)
            }
            .overlay(alignment: .top) {
                // La bande qui colle.
                Rectangle().fill(MemoNote.ink.opacity(0.07)).frame(height: 18)
            }
    }

    private var cover: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(place).font(MemoNote.hand(.title3)).lineLimit(3).minimumScaleFactor(0.7)
            if isHere { Text("Tu y es").font(.footnote.weight(.bold)) }
            Spacer(minLength: 0)
            Image(systemName: "eye.slash.fill").font(.footnote).opacity(0.45)
        }
        .multilineTextAlignment(.leading)
    }

    private var inside: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(memo.text).font(MemoNote.hand(.title3)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let until = until { Text(until).font(.footnote.weight(.semibold)).opacity(0.7) }
        }
        .multilineTextAlignment(.leading)
        .padding(.bottom, memo.once ? 40 : 0)
    }

    private var seen: some View {
        Button(action: done) {
            Label("Vu", systemImage: "checkmark")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color(hex: 0xFFFDF4))
                .padding(.horizontal, Theme.Spacing.m)
                .frame(minHeight: 44)
                .background(MemoNote.ink, in: Capsule())
        }
        .buttonStyle(.pltTap)
        .padding(6)
        .accessibilityLabel("Vu, enlever ce mémo")
    }

    static func hand(_ style: Font.TextStyle) -> Font {
        return Font.custom("Noteworthy-Bold", size: style == .title3 ? 20 : 17, relativeTo: style)
    }
}

/// Rien de collé encore : une feuille vierge.
struct MemoBlank: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Text("Aucun mémo")
            .font(MemoNote.hand(.title3))
            .foregroundStyle(MemoNote.ink.opacity(0.7))
            .padding(14)
            .frame(width: 170, height: 160)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 3, bottomTrailingRadius: 26, topTrailingRadius: 3)
                    .fill(Color(hex: 0xFFE27A))
                    .shadow(color: .black.opacity(0.28), radius: 6, y: 5)
            }
            .rotationEffect(.degrees(-3))
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Spacing.m)
    }
}
