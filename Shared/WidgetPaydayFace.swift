import SwiftUI

/// Les jours jusqu'à la paie, une pièce par jour. Creuse : le compte sera à sec.
struct WidgetPaydayFace: View {
    let payday: WidgetSnapshot.Payday
    let now: Date
    let calendar: Calendar

    private static let columns: Int = 7
    /// Au-delà, les dernières pièces se confondent.
    private static let most: Int = 21

    private var palette: Palette { return Theme.dark }

    var body: some View {
        let left: Int = payday.left(at: now, calendar: calendar) ?? 0
        let coins: [Bool] = payday.coins(at: now, calendar: calendar)
        VStack(alignment: .leading, spacing: 0) {
            Text(left == 0 ? "Aujourd'hui" : "Avant la paie")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                Text(left == 0 ? "C'est la paie" : "\(left)")
                    .font(.system(left == 0 ? .title2 : .largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
                if left > 0 { Text(left == 1 ? "jour" : "jours").font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(palette.textSecondary) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Spacer(minLength: Theme.Spacing.xs)
            if left == 0 {
                Image(systemName: "banknote.fill").font(.largeTitle).foregroundStyle(palette.accent)
            } else {
                rows(Array(coins.prefix(WidgetPaydayFace.most)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WidgetSnapshot.Payday.title(left) + (coins.contains(false) ? ", le compte ne tient pas jusque-là" : ""))
    }

    private func rows(_ coins: [Bool]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(0..<((coins.count + WidgetPaydayFace.columns - 1) / WidgetPaydayFace.columns), id: \.self) { (row: Int) in
                HStack(spacing: 4) {
                    ForEach(0..<WidgetPaydayFace.columns, id: \.self) { (column: Int) in
                        let index: Int = row * WidgetPaydayFace.columns + column
                        coin(index < coins.count ? coins[index] : nil, isToday: index == 0)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func coin(_ isHeld: Bool?, isToday: Bool) -> some View {
        if let isHeld = isHeld {
            ZStack {
                if isHeld {
                    Circle().fill(LinearGradient(colors: CoinJarDrawing.gold, startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    Circle().strokeBorder(palette.textSecondary, style: StrokeStyle(lineWidth: 1.2, dash: [2, 2]))
                }
                if isToday { Circle().strokeBorder(palette.textPrimary, lineWidth: 1.5) }
            }
            .frame(width: 14, height: 14)
        } else {
            Color.clear.frame(width: 14, height: 14)
        }
    }
}
