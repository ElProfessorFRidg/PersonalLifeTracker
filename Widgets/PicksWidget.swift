import SwiftUI
import WidgetKit

/// « Pour toi » : ce qui sert maintenant. Un toucher ouvre la fonction.
struct PicksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "plt.picks", provider: SnapshotProvider()) { entry in
            PicksWidgetView(entry: entry)
        }
        .configurationDisplayName("Pour toi")
        .description("La bonne fonction au bon moment.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

private struct PicksWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WidgetSnapshotEntry

    private var picks: [WidgetPick] {
        guard case .ready(let snapshot) = entry.content else { return [] }
        return snapshot.picks(at: entry.date)
    }

    var body: some View {
        content
            .containerBackground(for: .widget) { WidgetBackdrop(tone: picks.first?.tone ?? .neutral) }
            // En moyen, chaque ligne ouvre la sienne ; autour, la première.
            .widgetURL(picks.first.flatMap { WidgetLink.url(for: $0.moduleID) })
    }

    @ViewBuilder
    private var content: some View {
        if case .ready(let snapshot) = entry.content {
            let next: String = WidgetTexts.next(snapshot.nextSlot(after: entry.date), now: entry.date, calendar: Calendar.current)
            if family == .accessoryRectangular {
                locked(next: next)
            } else {
                WidgetPicksFace(picks: picks, quiet: next, size: family == .systemSmall ? .small : .medium)
            }
        } else {
            WidgetFallbackView(content: entry.content)
        }
    }

    private func locked(next: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(picks.first?.title ?? next, systemImage: picks.first?.symbol ?? "calendar")
                .font(.system(.headline, design: .rounded))
                .widgetAccentable()
            if let reason = picks.first?.reason, !reason.isEmpty { Text(reason).font(.caption).privacySensitive() }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
