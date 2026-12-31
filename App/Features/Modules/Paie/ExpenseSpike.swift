import SwiftUI

/// Le pique-notes du comptoir : chaque frais du mois s'embroche, le dernier au-dessus. Ce qu'on te doit reste jaune.
/// La liste dessous dit la même chose, ce dessin est donc muet pour VoiceOver.
struct ExpenseSpike: View {
    struct Paper: Identifiable, Equatable {
        let id: String
        let title: String
        let amount: String
        let isOwed: Bool
    }

    @Environment(\.palette) private var palette
    /// Du plus ancien au plus récent.
    let papers: [Paper]

    /// Au-delà, les plus vieux passent sous la pile.
    static let shown: Int = 6
    private static let size: CGSize = CGSize(width: 280, height: 214)
    private static let step: CGFloat = 25

    var body: some View {
        let visible: [Paper] = Array(papers.suffix(ExpenseSpike.shown))
        return ZStack {
            Ellipse().fill(palette.surfaceRaised)
                .overlay { Ellipse().strokeBorder(palette.edge, lineWidth: 1) }
                .frame(width: 150, height: 30)
                .position(x: 140, y: 196)
            needle(from: 14, to: 194)
            ForEach(Array(visible.enumerated()), id: \.element.id) { (index: Int, paper: Paper) in
                slip(paper)
                    .modifier(SpikeFall(angle: ExpenseSpike.tilt(paper.id)))
                    .position(x: 140, y: 172 - CGFloat(index) * ExpenseSpike.step)
                    .zIndex(Double(index))
                    .transition(.asymmetric(insertion: .identity, removal: .offset(y: -200).combined(with: .opacity)))
            }
            // La pointe repasse devant le papier du dessus.
            needle(from: 14, to: visible.isEmpty ? 14 : 172 - CGFloat(visible.count - 1) * ExpenseSpike.step - 4)
                .zIndex(20)
        }
        .frame(width: ExpenseSpike.size.width, height: ExpenseSpike.size.height)
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sensoryFeedback(.impact(weight: .medium), trigger: papers.count) { (old: Int, new: Int) in new > old }
        .accessibilityHidden(true)
    }

    private func needle(from top: CGFloat, to bottom: CGFloat) -> some View {
        Capsule()
            .fill(LinearGradient(colors: [Color(hex: 0xF2F5FA), Color(hex: 0x9AA4B5)], startPoint: .top, endPoint: .bottom))
            .frame(width: 4, height: max(0, bottom - top))
            .position(x: 140, y: (top + bottom) / 2)
    }

    private func slip(_ paper: Paper) -> some View {
        HStack(spacing: Theme.Spacing.xl) {
            Text(paper.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text(paper.amount).lineLimit(1).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(.footnote, design: .monospaced).weight(.bold))
        .minimumScaleFactor(0.6)
        .foregroundStyle(Color(hex: 0x2B2A26))
        .padding(.horizontal, 12)
        .frame(width: 232, height: 36)
        .background {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color(hex: paper.isOwed ? 0xFFE27A : 0xFBF9F2))
                .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
        }
    }

    /// Le même angle à chaque ouverture.
    private static func tilt(_ id: String) -> Double {
        let sum: Int = id.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 997 }
        return Double(sum % 15) - 7
    }
}

/// La descente le long de la pointe, une fois. Mouvement réduit : le papier est déjà en place.
private struct SpikeFall: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @State private var isDown: Bool = false
    let angle: Double

    func body(content: Content) -> some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        let isPlaced: Bool = isDown || isStill
        return content
            .rotationEffect(.degrees(isPlaced ? angle : angle * -3))
            .offset(y: isPlaced ? 0 : -210)
            .opacity(isPlaced ? 1 : 0)
            .animation(isStill ? nil : .spring(duration: 0.5, bounce: 0.22), value: isDown)
            .onAppear { isDown = true }
    }
}
