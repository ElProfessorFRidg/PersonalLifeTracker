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
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct ExamWidgetView: View {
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
                WidgetExamFace(name: exam.name, days: days)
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
}
