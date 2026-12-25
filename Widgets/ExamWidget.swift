import SwiftUI
import WidgetKit

/// Chaque jour avant l'épreuve, une case. Un toucher ouvre Mode examens.
struct ExamWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "plt.exam", provider: SnapshotProvider()) { entry in
            ExamWidgetView(entry: entry)
        }
        .configurationDisplayName("Examens")
        .description("Chaque jour qui reste, une case.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct ExamWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WidgetSnapshotEntry

    var body: some View {
        content
            .containerBackground(for: .widget) { WidgetBackdrop(tone: .study) }
            .widgetURL(WidgetLink.url(for: "exam_mode"))
    }

    @ViewBuilder
    private var content: some View {
        if case .ready(let snapshot) = entry.content {
            let days: [ExamPathDay] = snapshot.exam?.days(at: entry.date, calendar: Calendar.current) ?? []
            if let exam = snapshot.exam, !days.isEmpty {
                ready(exam.name, days: days)
            } else if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "graduationcap.fill")
                }
                .accessibilityLabel("Aucun examen")
            } else if family == .accessoryInline || family == .accessoryRectangular {
                Text("Aucun examen")
            } else {
                Text("Aucun examen")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Theme.dark.textPrimary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        } else {
            WidgetFallbackView(content: entry.content)
        }
    }

    @ViewBuilder
    private func ready(_ name: String, days: [ExamPathDay]) -> some View {
        let left: Int = WidgetSnapshot.Exam.left(days) ?? 0
        switch family {
        case .accessoryInline:
            Label("\(name) \(WidgetExamFace.title(left).lowercased())", systemImage: "graduationcap.fill")
        case .accessoryCircular:
            // L'anneau se vide sur les cent derniers jours.
            Gauge(value: Double(min(100, left)), in: 0...100) {
                Text("jours")
            } currentValueLabel: {
                Text("\(left)").font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
            }
            .gaugeStyle(.accessoryCircular)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name), \(WidgetExamFace.title(left))")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label(name, systemImage: "graduationcap.fill").font(.caption.weight(.semibold)).lineLimit(1).widgetAccentable()
                Text(WidgetExamFace.title(left)).font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            WidgetExamFace(name: name, days: days)
        }
    }
}
