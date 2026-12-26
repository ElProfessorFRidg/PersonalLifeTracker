import SwiftUI

/// La valise de « Départ en vacances » : chaque étape faite colle son autocollant. Toutes collées, l'avion passe.
/// La liste dessous dit la même chose, ce dessin est donc muet pour VoiceOver.
struct TripSuitcase: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let steps: [QuoPrepStep]
    let done: Set<String>
    let onToggle: (String) -> Void

    private static let size: CGSize = CGSize(width: 292, height: 168)
    private static let tint: Color = Color(hex: 0xE46F4A)
    /// Une place, un angle et une couleur par autocollant, toujours les mêmes.
    private static let spots: [(x: CGFloat, y: CGFloat, angle: Double, tone: UInt32)] = [
        (52, 48, -10, 0x2FA88A), (122, 40, 6, 0xF3C34B), (193, 50, -5, 0x3F7BD8), (247, 92, 9, 0xD9569C),
        (60, 118, 8, 0x7A5BD0), (133, 112, -8, 0xE9ECF5), (198, 124, 5, 0x39A3C6)
    ]

    private var isReady: Bool { return !steps.isEmpty && steps.allSatisfy { done.contains($0.id) } }

    var body: some View {
        ZStack {
            handle
            shell
            ForEach(Array(steps.prefix(TripSuitcase.spots.count).enumerated()), id: \.element.id) { (item: (offset: Int, element: QuoPrepStep)) in
                sticker(item.element, at: TripSuitcase.spots[item.offset])
            }
        }
        .frame(width: TripSuitcase.size.width, height: TripSuitcase.size.height)
        .keyframeAnimator(initialValue: 0.0, trigger: isReady) { suitcase, angle in
            suitcase.rotationEffect(.degrees(isReady ? angle : 0), anchor: .bottomTrailing)
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(0, duration: 0.25)
                CubicKeyframe(6, duration: 0.18)
                CubicKeyframe(0, duration: 0.16)
                CubicKeyframe(2, duration: 0.12)
                CubicKeyframe(0, duration: 0.12)
            }
        }
        .padding(.top, 28)
        .overlay(alignment: .top) { if isReady && !reducesMotion && !reducesAnimations { TripPlane().allowsHitTesting(false) } }
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.success, trigger: isReady) { (_: Bool, new: Bool) in new }
        .sensoryFeedback(.impact(weight: .medium), trigger: done.count) { (old: Int, new: Int) in new > old }
        .accessibilityHidden(true)
    }

    private var handle: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(Color(hex: 0x6A3222), lineWidth: 9)
            .frame(width: 84, height: 48)
            .offset(y: -TripSuitcase.size.height / 2)
    }

    private var shell: some View {
        RoundedRectangle(cornerRadius: 30, style: .continuous)
            .fill(TripSuitcase.tint)
            .overlay {
                // Les nervures de la coque.
                HStack(spacing: 0) {
                    ForEach(0..<6, id: \.self) { (_: Int) in
                        Spacer(minLength: 0)
                        Capsule().fill(Color.black.opacity(0.10)).frame(width: 4)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 16)
            }
            .overlay { RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 3) }
            .overlay(alignment: .topLeading) { corner(0) }
            .overlay(alignment: .topTrailing) { corner(90) }
            .overlay(alignment: .bottomTrailing) { corner(180) }
            .overlay(alignment: .bottomLeading) { corner(270) }
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }

    private func corner(_ angle: Double) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: 30, bottomLeadingRadius: 0, bottomTrailingRadius: 26, topTrailingRadius: 0, style: .continuous)
            .fill(Color(hex: 0x6A3222))
            .frame(width: 30, height: 30)
            .rotationEffect(.degrees(angle))
    }

    private func sticker(_ step: QuoPrepStep, at spot: (x: CGFloat, y: CGFloat, angle: Double, tone: UInt32)) -> some View {
        let isOn: Bool = done.contains(step.id)
        let ink: Color = spot.tone == 0xE9ECF5 || spot.tone == 0xF3C34B ? Color(hex: 0x3A2A20) : Color.white
        return Button { onToggle(step.id) } label: {
            ZStack {
                Circle()
                    .strokeBorder(Color.white.opacity(isOn ? 0 : 0.55), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                Image(systemName: QuoPrepRules.symbol(step.id))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(isOn ? 0 : 0.7))
                Circle().fill(Color(hex: spot.tone))
                    .overlay { Circle().strokeBorder(Color.white, lineWidth: 3) }
                    .overlay { Image(systemName: QuoPrepRules.symbol(step.id)).font(.system(size: 20, weight: .bold)).foregroundStyle(ink) }
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
                    // Collé d'un coup : il arrive de plus près.
                    .scaleEffect(isOn ? 1 : 1.9)
                    .opacity(isOn ? 1 : 0)
                    .rotationEffect(.degrees(isOn ? spot.angle : spot.angle + 24))
            }
            .frame(width: 54, height: 54)
            .contentShape(Circle())
        }
        .buttonStyle(.pltTap)
        .pltAnimation(.spring(duration: 0.35, bounce: 0.3), value: isOn)
        .position(x: spot.x, y: spot.y)
    }
}

/// Un passage d'avion, une fois.
private struct TripPlane: View {
    @Environment(\.palette) private var palette
    @State private var hasFlown: Bool = false

    var body: some View {
        GeometryReader { (proxy: GeometryProxy) in
            Image(systemName: "airplane")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(palette.heroOn)
                .rotationEffect(.degrees(-8))
                .position(x: hasFlown ? proxy.size.width + 40 : -40, y: hasFlown ? 0 : 26)
                .animation(.easeInOut(duration: 1.8), value: hasFlown)
        }
        .frame(height: 30)
        .onAppear { hasFlown = true }
    }
}
