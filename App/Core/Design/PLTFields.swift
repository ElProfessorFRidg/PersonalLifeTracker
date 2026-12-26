import SwiftUI

/// Petite pilule, zone de touche de 44 pt. Style par défaut dans les cartes, pour qu'une action ne ressemble jamais à du texte.
struct PLTTextButtonStyle: ButtonStyle {
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.pltHeroTone) private var heroTone
    var onAccent: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let well: Color = heroTone.map { PLTHeroColors(tone: $0, palette: palette).well } ?? palette.accentSoft
        let fill: Color = configuration.role == .destructive ? palette.dangerSoft : well
        return configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(configuration.role == .destructive ? palette.danger : (onAccent ? palette.heroOn : palette.accent))
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .frame(minHeight: 36)
            .background(fill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
    @Environment(\.pltOnSurface) private var isOnSurface

    func _body(configuration: TextField<Self._Label>) -> some View {
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
        return configuration
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.s)
            .frame(minHeight: 48)
            .background(isOnSurface ? palette.fill : palette.surface, in: shape)
            .overlay { shape.strokeBorder(isOnSurface ? palette.separator : palette.edge, lineWidth: 1).allowsHitTesting(false) }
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
    private let isKnown: Bool
    private let wraps: Bool

    /// `isKnown` : valeur trouvée par l'app, en grisé tant que tu n'y touches pas. `wraps` : après la dernière valeur, la première.
    init(_ title: String, valueText: String, value: Binding<Int>, in range: ClosedRange<Int>, step: Int = 1, isKnown: Bool = false, wraps: Bool = false) {
        self.title = title
        self.valueText = valueText
        self.wraps = wraps
        self._value = value
        self.range = range
        self.step = step
        self.isKnown = isKnown
    }

    nonisolated static func wrapped(_ value: Int, in range: ClosedRange<Int>) -> Int {
        if value < range.lowerBound { return range.upperBound }
        return value > range.upperBound ? range.lowerBound : value
    }

    private var stepped: Binding<Int> {
        if !wraps { return $value }
        return Binding(get: { value }, set: { (new: Int) in value = PLTStepperRow.wrapped(new, in: range) })
    }

    private var bounds: ClosedRange<Int> {
        return wraps ? (range.lowerBound - step)...(range.upperBound + step) : range
    }

    var body: some View {
        Stepper(value: stepped, in: bounds, step: step) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                Text(valueText)
                    .font(.body.weight(.semibold).monospacedDigit())
                    .foregroundStyle(isKnown ? palette.textSecondary : palette.textPrimary)
            }
        }
        .frame(minHeight: 44)
        .accessibilityLabel(title)
        .accessibilityValue(valueText)
    }
}

/// Champ de texte : la valeur connue ou le nom du champ reste lisible en grisé (le gris du système est trop pâle ici).
struct PLTTextField: View {
    @Environment(\.palette) private var palette
    private let title: String
    @Binding private var text: String
    private let axis: Axis

    init(_ title: String, text: Binding<String>, axis: Axis = .horizontal) {
        self.title = title
        self._text = text
        self.axis = axis
    }

    var body: some View {
        TextField(title, text: $text, prompt: Text(title).foregroundStyle(palette.textSecondary), axis: axis)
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
            // Toucher le libellé ouvre les mêmes choix que la valeur.
            Menu {
                Picker(title, selection: $selection) { options }
                    .pickerStyle(.inline)
            } label: {
                Text(title)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .multilineTextAlignment(.leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            Picker(title, selection: $selection) { options }
                .labelsHidden()
                .pickerStyle(.menu)
                // Un nom de lieu tient sur une ligne : le libellé, plus court, prend le reste.
                .layoutPriority(1)
        }
        .frame(minHeight: 44)
    }
}

/// Une date : nom à gauche, jour à droite, l'un sous l'autre en très grand texte.
struct PLTDateRow: View {
    let title: String
    @Binding var date: Date

    init(_ title: String, date: Binding<Date>) {
        self.title = title
        _date = date
    }

    var body: some View {
        PLTPair {
            Text(title).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            DatePicker(title, selection: $date, displayedComponents: .date).labelsHidden()
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
    }
}

/// Un jour du mois en un toucher, comme sur un calendrier. 0 : le dernier jour, quel que soit le mois.
struct PLTMonthDayGrid: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var spot
    let title: String
    @Binding var day: Int

    init(_ title: String, day: Binding<Int>) {
        self.title = title
        _day = day
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            ForEach(0..<4, id: \.self) { (row: Int) in
                HStack(spacing: Theme.Spacing.xs) {
                    ForEach(1...7, id: \.self) { (column: Int) in cell(row * 7 + column, "\(row * 7 + column)") }
                }
            }
            // 29, 30, 31, puis la place de quatre jours pour le dernier.
            GeometryReader { (box: GeometryProxy) in
                let width: CGFloat = (box.size.width - 6 * Theme.Spacing.xs) / 7
                HStack(spacing: Theme.Spacing.xs) {
                    ForEach(29...31, id: \.self) { (value: Int) in cell(value, "\(value)").frame(width: max(0, width)) }
                    cell(0, "Dernier jour")
                }
            }
            .frame(height: 44)
        }
        .sensoryFeedback(.selection, trigger: day)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func cell(_ value: Int, _ text: String) -> some View {
        let isOn: Bool = day == value
        return Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { day = value }
        } label: {
            Text(text)
                .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(isOn ? palette.accentOn : palette.textPrimary)
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
                .background {
                    let shape: RoundedRectangle = RoundedRectangle(cornerRadius: 12, style: .continuous)
                    shape.fill(palette.fill)
                    if isOn { shape.fill(palette.accent).matchedGeometryEffect(id: "spot", in: spot) }
                }
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel(value == 0 ? text : "Le \(value)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Enregistrer un formulaire qui reste à l'écran : grisé tant que rien n'a changé, puis « Enregistré ».
struct PLTSaveButton: View {
    let isChanged: Bool
    let action: () -> Void
    @State private var hasSaved: Bool = false

    init(isChanged: Bool, action: @escaping () -> Void) {
        self.isChanged = isChanged
        self.action = action
    }

    var body: some View {
        Button {
            action()
            hasSaved = true
        } label: {
            if hasSaved && !isChanged {
                Label("Enregistré", systemImage: "checkmark")
            } else {
                Text("Enregistrer")
            }
        }
        .buttonStyle(.pltPrimary)
        .disabled(!isChanged)
        .sensoryFeedback(.success, trigger: hasSaved && !isChanged) { (_: Bool, isDone: Bool) in isDone }
    }
}
