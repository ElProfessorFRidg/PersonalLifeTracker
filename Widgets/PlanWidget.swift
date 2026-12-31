import SwiftUI
import WidgetKit

/// La semaine qui vient, sans ouvrir l'app. Un toucher ouvre le planning.
struct PlanWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "plt.plan", provider: SnapshotProvider()) { entry in
            PlanWidgetView(entry: entry)
        }
        .configurationDisplayName("Planning")
        .description("Tes sept prochains jours.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

private struct PlanWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WidgetSnapshotEntry

    var body: some View {
        content
            .containerBackground(for: .widget) { WidgetBackdrop(tone: .neutral) }
            .widgetURL(WidgetLink.url(for: WidgetPlan.link))
    }

    @ViewBuilder
    private var content: some View {
        if case .ready(let snapshot) = entry.content {
            let slots: [WidgetSnapshot.Slot] = snapshot.plan ?? snapshot.upcoming
            switch family {
            case .accessoryRectangular: lockScreen(slots.filter { $0.end > entry.date })
            case .systemSmall: WidgetPlanFace(slots: slots, now: entry.date, calendar: Calendar.current, size: .small)
            case .systemLarge: WidgetPlanFace(slots: slots, now: entry.date, calendar: Calendar.current, size: .large)
            default: WidgetPlanFace(slots: slots, now: entry.date, calendar: Calendar.current, size: .medium)
            }
        } else {
            WidgetFallbackView(content: entry.content)
        }
    }

    private func lockScreen(_ slots: [WidgetSnapshot.Slot]) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if slots.isEmpty { Text(WidgetTexts.nothingPlanned) }
            ForEach(slots.prefix(3), id: \.start) { (slot: WidgetSnapshot.Slot) in
                Text(WidgetTexts.next(slot, now: entry.date, calendar: Calendar.current))
                    .font(.system(.footnote, design: .rounded).weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
