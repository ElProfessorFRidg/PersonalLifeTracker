import SwiftUI

/// La borne : son écran montre ton pointage. Enregistré, le badge s'y pose et le voyant passe au vert.
/// Toucher le badge enregistre, comme le bouton du bas : le dessin est donc muet pour VoiceOver.
struct BadgeReader: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let time: String
    /// Le chiffre à l'écran est déjà noté.
    let isSaved: Bool
    /// Rien de saisi : l'heure de l'app, en gris.
    let isGuess: Bool
    let save: () -> Void

    private static let size: CGSize = CGSize(width: 280, height: 190)
    private static let shell: Color = Color(hex: 0x2A3040)

    var body: some View {
        ZStack {
            reader.position(x: 98, y: 95)
            badge
                .rotationEffect(.degrees(isSaved ? -4 : 9))
                .position(x: isSaved ? 148 : 226, y: isSaved ? 128 : 116)
                .animation(reducesMotion || reducesAnimations ? nil : .spring(duration: 0.45, bounce: 0.3), value: isSaved)
        }
        .frame(width: BadgeReader.size.width, height: BadgeReader.size.height)
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sensoryFeedback(.success, trigger: isSaved) { (_: Bool, new: Bool) in new }
        .accessibilityHidden(true)
    }

    private var reader: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                light(Color(hex: 0xFF6B5E), isOn: !isSaved)
                light(Color(hex: 0x55E08A), isOn: isSaved)
                Spacer(minLength: 0)
            }
            Text(time)
                .font(.system(size: 26, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(Color(hex: 0x13301F).opacity(isGuess && !isSaved ? 0.5 : 1))
                .contentTransition(.numericText())
                .pltAnimation(.snappy, value: time)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color(hex: 0xB5DDB9), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Image(systemName: "wave.3.right")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.35))
                .frame(maxHeight: .infinity)
        }
        .padding(14)
        .frame(width: 160, height: 176)
        .background(BadgeReader.shell, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 2) }
    }

    private func light(_ color: Color, isOn: Bool) -> some View {
        Circle()
            .fill(color.opacity(isOn ? 1 : 0.22))
            .frame(width: 10, height: 10)
            .shadow(color: color.opacity(isOn ? 0.9 : 0), radius: 5)
            .pltAnimation(.easeOut(duration: 0.2), value: isOn)
    }

    private var badge: some View {
        Button(action: save) {
            VStack(spacing: 7) {
                Capsule().fill(Color.black.opacity(0.18)).frame(width: 22, height: 5)
                Circle().fill(palette.work)
                    .frame(width: 34, height: 34)
                    .overlay { Image(systemName: "person.fill").font(.system(size: 17, weight: .bold)).foregroundStyle(Color(hex: 0xFBF9F2)) }
                Capsule().fill(Color.black.opacity(0.28)).frame(width: 42, height: 5)
                Capsule().fill(Color.black.opacity(0.16)).frame(width: 30, height: 5)
            }
            .padding(.vertical, 9)
            .frame(width: 74, height: 104)
            .background(Color(hex: 0xFBF9F2), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .shadow(color: .black.opacity(0.35), radius: 7, y: 4)
        }
        .buttonStyle(.pltTap)
        .allowsHitTesting(!isSaved)
    }
}
