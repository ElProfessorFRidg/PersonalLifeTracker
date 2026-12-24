import SwiftUI

private func pltButtonBody(label: AnyView, fill: Color, foreground: Color, palette: Palette, pressed: Bool, enabled: Bool) -> some View {
    label
        .font(.headline)
        .foregroundStyle(enabled ? foreground : palette.textSecondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: 52)
        .padding(.horizontal, Theme.Spacing.m)
        .background(enabled ? fill : palette.fill, in: Capsule())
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

extension ButtonStyle where Self == PLTPrimaryButtonStyle {
    static var pltPrimary: PLTPrimaryButtonStyle { return PLTPrimaryButtonStyle() }
}

extension ButtonStyle where Self == PLTSecondaryButtonStyle {
    static var pltSecondary: PLTSecondaryButtonStyle { return PLTSecondaryButtonStyle() }
}

extension ButtonStyle where Self == PLTDestructiveButtonStyle {
    static var pltDestructive: PLTDestructiveButtonStyle { return PLTDestructiveButtonStyle() }
}
