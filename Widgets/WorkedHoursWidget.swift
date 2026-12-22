import SwiftUI
import WidgetKit

/// « Mes heures » : taf du jour et de la semaine.
struct WorkedHoursWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "plt.hours", provider: SnapshotProvider()) { entry in
            WorkedHoursView(entry: entry)
        }
        .configurationDisplayName("Mes heures")
        .description("Tes heures de taf du jour et de la semaine.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct WorkedHoursView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let entry: WidgetSnapshotEntry

    var body: some View {
        content
            .containerBackground(for: .widget) { WidgetPalette.current(scheme).surface }
    }

    @ViewBuilder
    private var content: some View {
        if case .ready(let snapshot) = entry.content {
            ready(today: WidgetTexts.hours(snapshot.todayMinutes(.work, now: entry.date, calendar: Calendar.current)),
                  week: WidgetTexts.hours(snapshot.weekMinutes(.work, now: entry.date)))
        } else {
            WidgetFallbackView(content: entry.content)
        }
    }

    @ViewBuilder
    private func ready(today: String, week: String) -> some View {
        switch family {
        case .accessoryInline:
            Label("Taf semaine \(week)", systemImage: "briefcase.fill")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text(week).font(.caption.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                    Text("semaine").font(.system(size: 9))
                }
                .padding(4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Taf cette semaine : \(week)")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label("Taf", systemImage: "briefcase.fill").font(.caption.weight(.semibold)).widgetAccentable()
                Text("Aujourd'hui \(today)").font(.headline)
                Text("Semaine \(week)").font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            home(today: today, week: week)
        }
    }

    private func home(today: String, week: String) -> some View {
        let palette: Palette = WidgetPalette.current(scheme)
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Label("Taf", systemImage: "briefcase.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.work)
            Spacer(minLength: 0)
            Text("Semaine").font(.caption).foregroundStyle(palette.textSecondary)
            Text(week)
                .font(.title.weight(.bold).monospacedDigit())
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .widgetAccentable()
            Text("Aujourd'hui \(today)").font(.caption).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
