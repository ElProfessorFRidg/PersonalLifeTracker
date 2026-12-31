import SwiftUI
import AppIntents

/// Coche une chose à faire depuis le widget. S'exécute dans l'app, sans l'ouvrir : elle seule a la liste.
struct CheckTodoIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Cocher une chose à faire"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Chose à faire")
    var todoID: String

    init() {}

    init(todoID: String) {
        self.todoID = todoID
    }

    func perform() async throws -> some IntentResult {
        #if !LIFE_TRACKER_WIDGETS
        await TodoReminder.check(id: todoID)
        #endif
        return .result()
    }
}

/// La liste, une coche par ligne. Ici et pas dans l'extension : l'app montre le même dessin en aperçu.
struct WidgetTodoFace: View {
    enum Size { case small, medium, large }

    let tasks: [WidgetSnapshot.TodoLine]
    let now: Date
    let calendar: Calendar
    let size: Size

    private var palette: Palette { return Theme.dark }

    var body: some View {
        if tasks.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title)
                    .foregroundStyle(palette.accent)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Text("Rien à faire")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            // Jamais une ligne coupée : autant que la place le permet.
            ViewThatFits(in: .vertical) {
                ForEach(counts, id: \.self) { (count: Int) in rows(count) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var counts: [Int] {
        switch size {
        case .small: return [3, 2, 1]
        case .medium: return [3, 2, 1]
        case .large: return [7, 6, 5, 4, 3]
        }
    }

    private func rows(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text("À faire").font(.caption.weight(.semibold)).foregroundStyle(palette.textSecondary)
                Spacer(minLength: 0)
                if tasks.count > count {
                    Text("+\(tasks.count - count)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityLabel("\(tasks.count - count) de plus")
                }
            }
            ForEach(tasks.prefix(count), id: \.id) { (task: WidgetSnapshot.TodoLine) in
                Toggle(isOn: false, intent: CheckTodoIntent(todoID: task.id)) { label(task) }
                    .toggleStyle(WidgetCheckStyle())
            }
        }
    }

    @ViewBuilder
    private func label(_ task: WidgetSnapshot.TodoLine) -> some View {
        let isLate: Bool = task.isLate(at: now, calendar: calendar)
        VStack(alignment: .leading, spacing: 0) {
            Text(task.text)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(palette.textPrimary)
                .privacySensitive()
            if let when = task.when(at: now, calendar: calendar) {
                Text(when)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(isLate ? palette.danger : palette.textSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Cochée tout de suite, le temps que l'app réponde.
private struct WidgetCheckStyle: ToggleStyle {
    private var palette: Palette { return Theme.dark }

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(configuration.isOn ? palette.accent : palette.textSecondary)
                .contentTransition(.symbolEffect(.replace))
            configuration.label
                .strikethrough(configuration.isOn)
                .opacity(configuration.isOn ? 0.5 : 1)
        }
        .frame(minHeight: 34)
        .contentShape(Rectangle())
    }
}
