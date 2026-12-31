import SwiftUI
import WidgetKit

/// Ta ville du mois. Un toucher ouvre la carte de l'année.
struct CityWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "plt.city", provider: CityProvider()) { entry in
            CityWidgetView(entry: entry)
        }
        .configurationDisplayName("Ta ville du mois")
        .description("Un immeuble par journée.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

/// Les mêmes données que les autres widgets, plus une image à chaque changement de ciel.
struct CityProvider: TimelineProvider {
    private let base: SnapshotProvider = SnapshotProvider()

    func placeholder(in context: Context) -> WidgetSnapshotEntry { return base.placeholder(in: context) }

    func getSnapshot(in context: Context, completion: @escaping (WidgetSnapshotEntry) -> Void) {
        base.getSnapshot(in: context, completion: completion)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetSnapshotEntry>) -> Void) {
        base.getTimeline(in: context) { (timeline: Timeline<WidgetSnapshotEntry>) in
            guard let first = timeline.entries.first, let last = timeline.entries.last else { return completion(timeline) }
            let today: Date = Calendar.current.startOfDay(for: first.date)
            let turns: [Date] = CitySky.turns.compactMap { Calendar.current.date(bySettingHour: $0, minute: 0, second: 0, of: today) }
            let added: [WidgetSnapshotEntry] = turns.filter { $0 > first.date && $0 < last.date }.map { WidgetSnapshotEntry(date: $0, content: first.content) }
            completion(Timeline(entries: (timeline.entries + added).sorted { $0.date < $1.date }, policy: timeline.policy))
        }
    }
}

private struct CityWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WidgetSnapshotEntry

    var body: some View {
        content
            .containerBackground(for: .widget) { CitySky(hour: Calendar.current.component(.hour, from: entry.date)) }
            .widgetURL(WidgetLink.url(for: "heatmap"))
    }

    private var size: WidgetCityFace.Size {
        switch family {
        case .systemLarge: return .large
        case .systemMedium: return .medium
        default: return .small
        }
    }

    @ViewBuilder
    private var content: some View {
        if case .ready(let snapshot) = entry.content {
            let blocks: [CityBlock] = snapshot.cityBlocks(at: entry.date, calendar: Calendar.current)
            if blocks.isEmpty {
                Text("Ouvre l'app pour bâtir ton mois")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                WidgetCityFace(title: WidgetCityFace.title(entry.date, calendar: Calendar.current), blocks: blocks, size: size)
            }
        } else {
            WidgetFallbackView(content: entry.content)
        }
    }
}
