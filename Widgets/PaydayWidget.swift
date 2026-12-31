import SwiftUI
import WidgetKit

/// Les jours jusqu'à la paie. Un toucher ouvre la fonction.
struct PaydayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "plt.payday", provider: SnapshotProvider()) { entry in
            PaydayWidgetView(entry: entry)
        }
        .configurationDisplayName("Jusqu'à la paie")
        .description("Une pièce par jour qui reste.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryInline])
    }
}

private struct PaydayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WidgetSnapshotEntry

    var body: some View {
        content
            .containerBackground(for: .widget) { WidgetBackdrop(tone: .work) }
            .widgetURL(WidgetLink.url(for: "until_payday"))
    }

    @ViewBuilder
    private var content: some View {
        if case .ready(let snapshot) = entry.content {
            let calendar: Calendar = Calendar.current
            if let payday = snapshot.payday, let left = payday.left(at: entry.date, calendar: calendar) {
                switch family {
                case .accessoryInline:
                    Label(WidgetSnapshot.Payday.title(left), systemImage: "eurosign.circle")
                case .accessoryCircular:
                    // L'anneau se remplit à l'approche du virement.
                    Gauge(value: Double(30 - min(30, left)), in: 0...30) {
                        Image(systemName: "eurosign")
                    } currentValueLabel: {
                        Text(left == 0 ? "€" : "\(left)").font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                    }
                    .gaugeStyle(.accessoryCircular)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(WidgetSnapshot.Payday.title(left))
                default:
                    WidgetPaydayFace(payday: payday, now: entry.date, calendar: calendar)
                }
            } else if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "eurosign")
                }
                .accessibilityLabel("Jour de paie à régler")
            } else if family == .accessoryInline {
                Text("Jour de paie à régler")
            } else {
                Text("Règle ton jour de paie")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Theme.dark.textPrimary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        } else {
            WidgetFallbackView(content: entry.content)
        }
    }
}
