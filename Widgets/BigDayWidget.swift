import SwiftUI
import WidgetKit

/// Le jour J : une page d'éphéméride. Un toucher ouvre la fonction.
struct BigDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "plt.bigday", provider: SnapshotProvider()) { entry in
            BigDayWidgetView(entry: entry)
        }
        .configurationDisplayName("Le jour J")
        .description("Les jours qui restent.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct BigDayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WidgetSnapshotEntry

    var body: some View {
        content
            .containerBackground(for: .widget) { WidgetBackdrop(tone: .neutral) }
            .widgetURL(WidgetLink.url(for: "big_day"))
    }

    @ViewBuilder
    private var content: some View {
        if case .ready(let snapshot) = entry.content {
            let days: [WidgetSnapshot.BigDay] = snapshot.bigDays(at: entry.date, calendar: Calendar.current)
            if let first = days.first {
                ready(first, days: days)
            } else if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "calendar.badge.plus")
                }
                .accessibilityLabel("Aucun jour J")
            } else if family == .accessoryInline || family == .accessoryRectangular {
                Text("Aucun jour J")
            } else {
                Text("Aucun jour J")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Theme.dark.textPrimary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        } else {
            WidgetFallbackView(content: entry.content)
        }
    }

    @ViewBuilder
    private func ready(_ day: WidgetSnapshot.BigDay, days: [WidgetSnapshot.BigDay]) -> some View {
        let left: Int = day.left(at: entry.date, calendar: Calendar.current)
        switch family {
        case .accessoryInline:
            Label("\(day.name) \(WidgetExamFace.title(left).lowercased())", systemImage: day.symbol)
        case .accessoryCircular:
            // L'anneau se vide sur le dernier mois.
            Gauge(value: Double(min(30, left)), in: 0...30) {
                Image(systemName: day.symbol)
            } currentValueLabel: {
                Text(left == 0 ? "J" : "\(left)").font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
            }
            .gaugeStyle(.accessoryCircular)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(day.name), \(WidgetExamFace.title(left))")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label(day.name, systemImage: day.symbol).font(.caption.weight(.semibold)).lineLimit(1).widgetAccentable()
                Text(WidgetExamFace.title(left)).font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            WidgetBigDayFace(days: days, now: entry.date, calendar: Calendar.current, isWide: family == .systemMedium)
        }
    }
}
