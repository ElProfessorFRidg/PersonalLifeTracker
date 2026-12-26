import ActivityKit
import SwiftUI
import WidgetKit

/// La séance de concentration : le temps qui descend et la plante qu'elle fait pousser.
struct FocusLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            FocusLockScreenView(attributes: context.attributes, state: context.state, isOver: context.isStale)
                .widgetURL(WidgetLink.url(for: "focus"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    FocusPlantPicture(species: context.attributes.species).frame(height: 56)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.isStale ? "C'est fini" : "Concentration").font(.system(.headline, design: .rounded))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    FocusTimeLeft(state: context.state, isOver: context.isStale).font(.system(.title3, design: .rounded).weight(.bold)).frame(maxWidth: 80)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    SessionProgressBar(start: context.state.start, end: context.state.end, tint: WidgetColors(tone: .study, palette: Theme.dark).fill)
                }
            } compactLeading: {
                FocusPlantPicture(species: context.attributes.species).frame(height: 24)
            } compactTrailing: {
                FocusTimeLeft(state: context.state, isOver: context.isStale).font(.system(.caption, design: .rounded).weight(.bold)).frame(maxWidth: 48)
            } minimal: {
                Image(systemName: "leaf.fill").foregroundStyle(WidgetColors(tone: .work, palette: Theme.dark).fill)
            }
            .widgetURL(WidgetLink.url(for: "focus"))
        }
    }
}

private struct FocusLockScreenView: View {
    let attributes: FocusActivityAttributes
    let state: FocusActivityAttributes.ContentState
    let isOver: Bool

    private var palette: Palette { return Theme.dark }
    private var colors: WidgetColors { return WidgetColors(tone: .study, palette: palette) }

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            FocusPlantPicture(species: attributes.species).frame(height: 84)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(isOver ? "C'est fini, fais une pause" : "Concentration").font(.subheadline.weight(.semibold)).foregroundStyle(colors.secondary)
                FocusTimeLeft(state: state, isOver: isOver)
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.heroOn)
                SessionProgressBar(start: state.start, end: state.end, tint: colors.fill)
                Text("Fin à \(Formatting.clock(state.end, calendar: Calendar.current))").font(.footnote.monospacedDigit()).foregroundStyle(colors.secondary)
            }
        }
        .padding(14)
        .activityBackgroundTint(colors.base)
        .activitySystemActionForegroundColor(palette.heroOn)
        .accessibilityElement(children: .combine)
    }
}

/// Descend tout seul. Une fois finie, la séance dit sa durée.
private struct FocusTimeLeft: View {
    let state: FocusActivityAttributes.ContentState
    let isOver: Bool

    var body: some View {
        Group {
            if isOver {
                Text(Formatting.duration(seconds: Int(state.end.timeIntervalSince(state.start))))
            } else {
                Text(timerInterval: state.start...max(state.start, state.end), countsDown: true)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .multilineTextAlignment(.leading)
    }
}

private struct FocusPlantPicture: View {
    let species: Int

    var body: some View {
        let kind: FocusSpecies = FocusSpecies(rawValue: species) ?? .sunflower
        ZStack {
            PlantCanvas(species: kind, seed: 3, growth: 1)
            Canvas { (context: inout GraphicsContext, size: CGSize) in PlantCanvas.pot(in: context, size: size, species: kind) }
        }
        .aspectRatio(PlantCanvas.box.width / PlantCanvas.box.height, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
