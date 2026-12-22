import SwiftUI

/// Bouton texte : couleur d'accent, 44 pt. Style par défaut dans les cartes, pour qu'une action ne ressemble jamais à du texte.
struct PLTTextButtonStyle: ButtonStyle {
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled
    var onAccent: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(configuration.role == .destructive ? palette.danger : (onAccent ? palette.accentOn : palette.accent))
            .multilineTextAlignment(.leading)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
    }
}

extension ButtonStyle where Self == PLTTextButtonStyle {
    static var pltText: PLTTextButtonStyle { return PLTTextButtonStyle() }
}

/// Champ de saisie de l'app : fond doux, 44 pt, coins arrondis.
struct PLTFieldStyle: TextFieldStyle {
    @Environment(\.palette) private var palette

    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .padding(.horizontal, Theme.Spacing.s + Theme.Spacing.xs)
            .padding(.vertical, Theme.Spacing.s)
            .frame(minHeight: 44)
            .background(palette.surfaceRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).stroke(palette.separator, lineWidth: 1))
    }
}

extension TextFieldStyle where Self == PLTFieldStyle {
    static var plt: PLTFieldStyle { return PLTFieldStyle() }
}

/// Réglage par pas : nom à gauche, valeur bien visible, puis moins et plus. La valeur ne se coupe jamais en deux.
struct PLTStepperRow: View {
    @Environment(\.palette) private var palette
    private let title: String
    private let valueText: String
    @Binding private var value: Int
    private let range: ClosedRange<Int>
    private let step: Int

    init(_ title: String, valueText: String, value: Binding<Int>, in range: ClosedRange<Int>, step: Int = 1) {
        self.title = title
        self.valueText = valueText
        self._value = value
        self.range = range
        self.step = step
    }

    var body: some View {
        Stepper(value: $value, in: range, step: step) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                Text(valueText)
                    .font(.body.weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
            }
        }
        .frame(minHeight: 44)
        .accessibilityLabel(title)
        .accessibilityValue(valueText)
    }
}

/// Choix dans un menu : nom à gauche, choix à droite.
struct PLTPickerRow<Value: Hashable, Options: View>: View {
    private let title: String
    @Binding private var selection: Value
    private let options: Options

    init(_ title: String, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.title = title
        self._selection = selection
        self.options = options()
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            Text(title)
                .accessibilityHidden(true)
            Spacer(minLength: Theme.Spacing.s)
            Picker(title, selection: $selection) { options }
                .labelsHidden()
                .pickerStyle(.menu)
        }
        .frame(minHeight: 44)
    }
}
