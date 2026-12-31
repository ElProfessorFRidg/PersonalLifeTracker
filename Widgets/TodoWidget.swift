import SwiftUI
import WidgetKit

/// La liste à cocher. Un toucher ailleurs ouvre la fonction.
struct TodoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "plt.todos", provider: SnapshotProvider()) { entry in
            TodoWidgetView(entry: entry)
        }
        .configurationDisplayName("À faire")
        .description("Coche sans ouvrir l'app.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct TodoWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WidgetSnapshotEntry

    var body: some View {
        content
            .containerBackground(for: .widget) { WidgetBackdrop(tone: .neutral) }
            .widgetURL(WidgetLink.url(for: "todos"))
    }

    @ViewBuilder
    private var content: some View {
        if case .ready(let snapshot) = entry.content {
            let tasks: [WidgetSnapshot.TodoLine] = snapshot.tasks ?? []
            switch family {
            case .accessoryInline:
                Label(tasks.first?.text ?? "Rien à faire", systemImage: "checklist.unchecked").privacySensitive()
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: -2) {
                        Image(systemName: tasks.isEmpty ? "checkmark" : "checklist.unchecked").font(.caption.weight(.semibold))
                        Text("\(tasks.count)").font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tasks.count > 1 ? "\(tasks.count) choses à faire" : (tasks.isEmpty ? "Rien à faire" : "1 chose à faire"))
            case .accessoryRectangular:
                locked(tasks)
            default:
                WidgetTodoFace(tasks: tasks, now: entry.date, calendar: Calendar.current, size: size)
            }
        } else {
            WidgetFallbackView(content: entry.content)
        }
    }

    private var size: WidgetTodoFace.Size {
        switch family {
        case .systemSmall: return .small
        case .systemLarge: return .large
        default: return .medium
        }
    }

    private func locked(_ tasks: [WidgetSnapshot.TodoLine]) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if tasks.isEmpty { Label("Rien à faire", systemImage: "checkmark").font(.headline) }
            ForEach(tasks.prefix(3), id: \.id) { (task: WidgetSnapshot.TodoLine) in
                Label(task.text, systemImage: "circle").font(.system(.caption, design: .rounded).weight(.semibold))
            }
        }
        .lineLimit(1)
        .privacySensitive()
        .widgetAccentable()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
