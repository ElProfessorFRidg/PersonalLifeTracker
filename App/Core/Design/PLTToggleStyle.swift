import SwiftUI

/// Interrupteur de l'app : toute la ligne se touche, pas seulement le petit bouton de droite.
struct PLTToggleStyle: ToggleStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { configuration.isOn.toggle() }
        } label: {
            HStack(spacing: Theme.Spacing.m) {
                configuration.label
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                PLTSwitch(isOn: configuration.isOn, tint: tint)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: configuration.isOn)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(SwitchToggleStyle(tint: tint))
        }
    }
}

/// Dessin de l'interrupteur système, sans geste : la ligne autour reçoit le toucher.
struct PLTSwitch: View {
    let isOn: Bool
    let tint: Color

    var body: some View {
        Toggle("", isOn: .constant(isOn))
            .toggleStyle(SwitchToggleStyle(tint: tint))
            .labelsHidden()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
