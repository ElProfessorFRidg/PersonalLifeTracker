import SwiftUI

/// La page du jour : le nom sur le bandeau, les jours qui restent en grand. Les suivants à droite s'il y a la place.
struct WidgetBigDayFace: View {
    let days: [WidgetSnapshot.BigDay]
    let now: Date
    let calendar: Calendar
    let isWide: Bool

    private var palette: Palette { return Theme.dark }

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            if let first = days.first { page(first) }
            if isWide && days.count > 1 {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    ForEach(Array(days.dropFirst().prefix(3).enumerated()), id: \.offset) { (_: Int, day: WidgetSnapshot.BigDay) in
                        VStack(alignment: .leading, spacing: 0) {
                            Label(day.name, systemImage: day.symbol).font(.caption.weight(.semibold)).foregroundStyle(palette.textSecondary).lineLimit(1)
                            Text(WidgetExamFace.title(day.left(at: now, calendar: calendar)))
                                .font(.system(.headline, design: .rounded).monospacedDigit())
                                .foregroundStyle(palette.textPrimary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(days.prefix(isWide ? 4 : 1).map { "\($0.name), \(WidgetExamFace.title($0.left(at: now, calendar: calendar)))" }.joined(separator: ". "))
    }

    private func page(_ day: WidgetSnapshot.BigDay) -> some View {
        let left: Int = day.left(at: now, calendar: calendar)
        return VStack(spacing: 0) {
            Label(day.name, systemImage: day.symbol)
                .font(.system(.caption, design: .rounded).weight(.bold))
                .foregroundStyle(palette.accentOn)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, Theme.Spacing.s)
                .frame(maxWidth: .infinity, minHeight: 30)
                .background(palette.accent)
            VStack(spacing: -2) {
                Text(left == 0 ? "J" : "\(left)")
                    .font(.system(size: 60, weight: .black, design: .rounded).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                Text(left == 0 ? "C'est aujourd'hui" : (left == 1 ? "jour" : "jours"))
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, Theme.Spacing.s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(palette.surfaceRaised)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .frame(maxWidth: isWide && days.count > 1 ? 132 : .infinity)
    }
}
