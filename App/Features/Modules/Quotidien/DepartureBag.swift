import SwiftUI

/// Le sac de « Avant de partir » : touche un objet, il tombe dedans. Complet, le rabat se ferme.
/// La liste dessous dit la même chose, ce dessin est donc muet pour VoiceOver.
struct DepartureBag: View {
    @Environment(\.palette) private var palette
    let items: [String]
    let packed: Set<String>
    /// Idées en pointillé autour du sac, tant que la liste se remplit.
    var ideas: [String] = []
    let tint: Color
    let onToggle: (String) -> Void
    var onAdd: (String) -> Void = { _ in }

    private static let height: CGFloat = 214
    private static let bagWidth: CGFloat = 136
    /// Au-delà, la liste suffit.
    private static let shown: Int = 8

    private var isFull: Bool { return !items.isEmpty && items.allSatisfy { packed.contains($0) } }

    var body: some View {
        let visible: [String] = Array(items.prefix(DepartureBag.shown))
        let out: [String] = visible.filter { !packed.contains($0) } + ideas
        let inside: [String] = visible.filter { packed.contains($0) }
        GeometryReader { (proxy: GeometryProxy) in
            let width: CGFloat = proxy.size.width
            ZStack {
                back.position(x: width / 2, y: 142)
                ForEach(visible, id: \.self) { (item: String) in
                    object(item)
                        .position(place(item, out: out, inside: inside, width: width))
                        .zIndex(packed.contains(item) ? 1 : 3)
                }
                ForEach(ideas, id: \.self) { (idea: String) in
                    ghost(idea)
                        .position(place(idea, out: out, inside: inside, width: width))
                        .zIndex(3)
                }
                front.position(x: width / 2, y: 154).zIndex(2)
            }
        }
        .frame(height: DepartureBag.height)
        .keyframeAnimator(initialValue: 0.0, trigger: isFull) { bag, angle in
            bag.rotationEffect(.degrees(isFull ? angle : 0), anchor: .bottom)
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(0, duration: 0.3)
                CubicKeyframe(-4, duration: 0.12)
                CubicKeyframe(4, duration: 0.16)
                CubicKeyframe(-2, duration: 0.14)
                CubicKeyframe(0, duration: 0.14)
            }
        }
        .pltAnimation(.spring(duration: 0.5, bounce: 0.25), value: packed)
        .pltAnimation(.spring(duration: 0.4, bounce: 0.2), value: items)
        .sensoryFeedback(.selection, trigger: items.count)
        .sensoryFeedback(.success, trigger: isFull) { (_: Bool, new: Bool) in new }
        .accessibilityHidden(true)
    }

    // MARK: - Les objets

    @ViewBuilder
    private func face(_ item: String) -> some View {
        if let symbol = QuoChecklistRules.symbol(for: item) {
            Image(systemName: symbol).font(.system(size: 19, weight: .semibold))
        } else {
            Text(item.prefix(1).uppercased()).font(.system(size: 20, weight: .bold, design: .rounded))
        }
    }

    private func ghost(_ item: String) -> some View {
        Button { onAdd(item) } label: {
            face(item)
                .foregroundStyle(palette.textSecondary)
                .frame(width: 44, height: 44)
                .overlay { Circle().strokeBorder(palette.textTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])) }
                .contentShape(Circle())
        }
        .buttonStyle(.pltTap)
        .transition(.opacity)
    }

    private func object(_ item: String) -> some View {
        Button { onToggle(item) } label: {
            face(item)
            .foregroundStyle(palette.textPrimary)
            .frame(width: 44, height: 44)
            .background(palette.surfaceRaised, in: Circle())
            .overlay { Circle().strokeBorder(palette.edge, lineWidth: 1) }
        }
        .buttonStyle(.pltTap)
        .transition(.scale.combined(with: .opacity))
    }

    /// Dehors : en arc au-dessus du sac. Dedans : la tête qui dépasse.
    private func place(_ item: String, out: [String], inside: [String], width: CGFloat) -> CGPoint {
        if let rank = inside.firstIndex(of: item) {
            return CGPoint(x: width / 2 + CGFloat(rank % 3 - 1) * 34, y: 92 + CGFloat(rank / 3) * 16)
        }
        let rank: Int = out.firstIndex(of: item) ?? 0
        let offset: CGFloat = CGFloat(rank) - CGFloat(out.count - 1) / 2
        let step: CGFloat = min(56, (width - 48) / CGFloat(max(1, out.count - 1)))
        return CGPoint(x: width / 2 + offset * step, y: 26 + min(26, offset * offset * 5))
    }

    // MARK: - Le sac

    private var back: some View {
        RoundedRectangle(cornerRadius: 34, style: .continuous)
            .fill(tint)
            .overlay { RoundedRectangle(cornerRadius: 34, style: .continuous).fill(Color.black.opacity(0.45)) }
            .frame(width: DepartureBag.bagWidth, height: 132)
            .overlay(alignment: .top) {
                Capsule().stroke(tint, lineWidth: 6).frame(width: 40, height: 26).offset(y: -16)
            }
    }

    private var front: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 30, style: .continuous).fill(tint)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.black.opacity(0.22), lineWidth: 3)
                .frame(width: DepartureBag.bagWidth - 44, height: 44)
                .padding(.top, 48)
            // Le rabat descend quand tout y est.
            UnevenRoundedRectangle(topLeadingRadius: 30, bottomLeadingRadius: 44, bottomTrailingRadius: 44, topTrailingRadius: 30, style: .continuous)
                .fill(tint)
                .overlay {
                    UnevenRoundedRectangle(topLeadingRadius: 30, bottomLeadingRadius: 44, bottomTrailingRadius: 44, topTrailingRadius: 30, style: .continuous)
                        .fill(Color.white.opacity(0.18))
                }
                .overlay(alignment: .bottom) {
                    Image(systemName: "checkmark").font(.system(size: 18, weight: .heavy)).foregroundStyle(palette.background).padding(.bottom, 10)
                }
                .frame(width: DepartureBag.bagWidth, height: 74)
                .scaleEffect(y: isFull ? 1 : 0.001, anchor: .top)
                .offset(y: -28)
                .opacity(isFull ? 1 : 0)
        }
        .frame(width: DepartureBag.bagWidth, height: 108)
        .allowsHitTesting(false)
    }
}
