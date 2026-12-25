import SwiftUI
import SwiftData

/// « Fait », à cocher d'un toucher. Coché, ce n'est plus un bouton : la ligne ouvre la session.
struct PlanningTick: View {
    @Environment(\.palette) private var palette
    var isDone: Bool = false
    /// Lu par VoiceOver : « Marquer fait, lundi, 14:00 à 18:00 ».
    var label: String = ""
    var action: () -> Void = {}

    var body: some View {
        if isDone {
            content.accessibilityElement(children: .ignore).accessibilityLabel("Fait")
        } else {
            Button(action: action) { content }
                .buttonStyle(.pltTap)
                .accessibilityLabel("Marquer fait\(label.isEmpty ? "" : ", \(label)")")
        }
    }

    private var content: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle").font(.body.weight(.semibold))
                .contentTransition(.symbolEffect(.replace))
            Text("Fait").font(.subheadline.weight(.semibold))
        }
        .foregroundStyle(isDone ? palette.textSecondary : palette.accent)
        .padding(.horizontal, Theme.Spacing.s + Theme.Spacing.xs)
        .frame(minHeight: 44)
        .background(isDone ? Color.clear : palette.accentSoft, in: Capsule())
        .contentShape(Capsule())
    }
}

/// « Arrivée 13:52, départ 18:07 », mesuré par la position.
struct PlanningSeenText: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let start: Date
    /// Nil : toujours sur place.
    let end: Date?

    private var text: String {
        let arrival: String = "Arrivée \(Formatting.clock(start, calendar: PlanningSupport.calendar))"
        return end.map { "\(arrival), départ \(Formatting.clock($0, calendar: PlanningSupport.calendar))" } ?? arrival
    }

    var body: some View {
        Label {
            Text(text)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(0.7)
        } icon: {
            Image(systemName: "location.fill").imageScale(.small).accessibilityHidden(true)
        }
        .labelStyle(PlanningTightLabelStyle())
        .font(.footnote.weight(.medium).monospacedDigit())
        .foregroundStyle(palette.textPrimary)
    }
}

private struct PlanningTightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
            configuration.icon
            configuration.title
        }
    }
}
