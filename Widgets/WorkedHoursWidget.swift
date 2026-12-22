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
            .containerBackground(for: .widget) { WidgetBackdrop(tone: .work) }
    }

    @ViewBuilder
    private var content: some View {
        if case .ready(let snapshot) = entry.content {
            ready(snapshot, today: WidgetTexts.hours(snapshot.todayMinutes(.work, now: entry.date, calendar: Calendar.current)),
                  week: WidgetTexts.hours(snapshot.weekMinutes(.work, now: entry.date)))
        } else {
            WidgetFallbackView(content: entry.content)
        }
    }

    @ViewBuilder
    private func ready(_ snapshot: WidgetSnapshot, today: String, week: String) -> some View {
        switch family {
        case .accessoryInline:
            Label("Taf semaine \(week)", systemImage: "briefcase.fill")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text(week).font(.system(.caption, design: .rounded).weight(.bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
                    Text("semaine").font(.system(size: 9))
                }
                .padding(4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Taf cette semaine : \(week)")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label("Taf", systemImage: "briefcase.fill").font(.caption.weight(.semibold)).widgetAccentable()
                Text("Aujourd'hui \(today)").font(.system(.headline, design: .rounded))
                Text("Semaine \(week)").font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            home(snapshot, today: today, week: week)
        }
    }

    private func home(_ snapshot: WidgetSnapshot, today: String, week: String) -> some View {
        let palette: Palette = WidgetPalette.current(scheme)
        let colors: WidgetColors = WidgetColors(tone: .work, palette: palette)
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("Taf, semaine").font(.caption.weight(.semibold)).foregroundStyle(colors.secondary)
            Text(week)
                .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(palette.heroOn)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .widgetAccentable()
            Spacer(minLength: 0)
            weekBars(snapshot, colors: colors)
            Text("Aujourd'hui \(today)").font(.caption.monospacedDigit()).foregroundStyle(colors.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// Une barre par jour de la semaine, session en cours comprise.
    private func weekBars(_ snapshot: WidgetSnapshot, colors: WidgetColors) -> some View {
        let calendar: Calendar = Calendar.current
        let minutes: [Int] = (0..<7).map { (i: Int) -> Int in
            guard let day = calendar.date(byAdding: .day, value: i, to: snapshot.weekStart) else { return 0 }
            if calendar.isDate(day, inSameDayAs: entry.date) { return snapshot.todayMinutes(.work, now: entry.date, calendar: calendar) }
            if entry.date >= snapshot.weekEnd { return 0 }
            return snapshot.days.first(where: { calendar.isDate($0.date, inSameDayAs: day) })?.workMinutes ?? 0
        }
        let top: CGFloat = CGFloat(max(minutes.max() ?? 0, 1))
        return HStack(alignment: .bottom, spacing: 5) {
            ForEach(minutes.indices, id: \.self) { (i: Int) in
                Capsule()
                    .fill(minutes[i] > 0 ? colors.fill : colors.well)
                    .frame(maxWidth: .infinity)
                    .frame(height: minutes[i] > 0 ? max(8, CGFloat(minutes[i]) / top * 36) : 6)
            }
        }
        .frame(height: 36, alignment: .bottom)
        .accessibilityHidden(true)
    }
}
