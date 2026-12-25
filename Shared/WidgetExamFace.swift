import SwiftUI

/// L'examen, les jours avant la prochaine épreuve, et chaque jour qui reste.
struct WidgetExamFace: View {
    let name: String
    let days: [ExamPathDay]

    private var palette: Palette { return Theme.dark }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
            Text(title)
                .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            GeometryReader { (proxy: GeometryProxy) in
                let rows: Int = ExamPathCanvas.rows(count: days.count, in: proxy.size)
                let columns: Int = (days.count + rows - 1) / rows
                // Peu de jours : les cases ne deviennent pas des pavés.
                let side: CGFloat = min(26, proxy.size.width / CGFloat(max(1, columns)), proxy.size.height / CGFloat(rows))
                ExamPathCanvas(days: days, columns: max(1, columns), rows: rows, shown: 1, palette: palette)
                    .frame(width: side * CGFloat(columns), height: side * CGFloat(rows))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        guard let left = WidgetSnapshot.Exam.left(days) else { return "" }
        if left == 0 { return "Aujourd'hui" }
        return left == 1 ? "Demain" : "\(left)\u{00A0}jours"
    }
}
