import SwiftUI

private func pltButtonBody(label: AnyView, fill: Color, foreground: Color, palette: Palette, pressed: Bool, enabled: Bool) -> some View {
    label
        .font(.headline)
        .foregroundStyle(enabled ? foreground : palette.textSecondary)
        .multilineTextAlignment(.center)
        .padding(.vertical, Theme.Spacing.s)
        .frame(maxWidth: .infinity, minHeight: 52)
        .padding(.horizontal, Theme.Spacing.m)
        .background(enabled ? fill : palette.accentSoft.opacity(0.55), in: Capsule())
        .contentShape(Capsule())
        .scaleEffect(pressed ? 0.95 : 1)
        .opacity(pressed ? 0.85 : 1)
        .pltAnimation(.snappy(duration: 0.2), value: pressed)
}

/// Action principale : une seule par écran.
struct PLTPrimaryButtonStyle: ButtonStyle {
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        pltButtonBody(label: AnyView(configuration.label), fill: palette.accent, foreground: palette.accentOn,
                      palette: palette, pressed: configuration.isPressed, enabled: isEnabled)
    }
}

struct PLTSecondaryButtonStyle: ButtonStyle {
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        pltButtonBody(label: AnyView(configuration.label), fill: palette.accentSoft, foreground: palette.accent,
                      palette: palette, pressed: configuration.isPressed, enabled: isEnabled)
    }
}

/// Suppression et actions irréversibles. Toujours précédée d'une confirmation ou d'un "Annuler".
struct PLTDestructiveButtonStyle: ButtonStyle {
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        pltButtonBody(label: AnyView(configuration.label), fill: palette.danger, foreground: palette.dangerOn,
                      palette: palette, pressed: configuration.isPressed, enabled: isEnabled)
    }
}

/// Une ligne de liste : elle s'assombrit sous le doigt.
struct PLTRowButtonStyle: ButtonStyle {
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? 1 : 0.5)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(palette.textPrimary.opacity(configuration.isPressed ? 0.08 : 0))
                    .padding(Theme.Spacing.xs)
            }
            .pltAnimation(.smooth(duration: configuration.isPressed ? 0.05 : 0.3), value: configuration.isPressed)
    }
}

/// Tout le reste : une carte, une pastille ou une icône qui s'enfonce un peu.
struct PLTTapButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .pltAnimation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PLTRowButtonStyle {
    static var pltRow: PLTRowButtonStyle { return PLTRowButtonStyle() }
}

extension ButtonStyle where Self == PLTTapButtonStyle {
    static var pltTap: PLTTapButtonStyle { return PLTTapButtonStyle() }
}

extension ButtonStyle where Self == PLTPrimaryButtonStyle {
    static var pltPrimary: PLTPrimaryButtonStyle { return PLTPrimaryButtonStyle() }
}

extension ButtonStyle where Self == PLTSecondaryButtonStyle {
    static var pltSecondary: PLTSecondaryButtonStyle { return PLTSecondaryButtonStyle() }
}

extension ButtonStyle where Self == PLTDestructiveButtonStyle {
    static var pltDestructive: PLTDestructiveButtonStyle { return PLTDestructiveButtonStyle() }
}
