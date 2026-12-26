import SwiftUI

/// Les fériés d'une année empilés sur leur jour de la semaine : ceux du week-end sont perdus, le pont se voit.
struct HolidayWeekView: View {
    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .caption) private var size: CGFloat = 26
    /// Fériés de lundi (0) à dimanche (6). Vrai : il se prolonge avec un pont.
    let days: [[Bool]]

    private var tallest: Int { return max(1, days.map { $0.count }.max() ?? 1) }

    var body: some View {
        PLTGrow { (growth: Double) in
            HStack(alignment: .bottom, spacing: Theme.Spacing.xs) {
                ForEach(0..<7, id: \.self) { (index: Int) in
                    VStack(spacing: 4) {
                        ForEach(Array(days[index].enumerated()), id: \.offset) { (_: Int, hasBridge: Bool) in
                            token(hasBridge: hasBridge, isLost: index >= 5)
                        }
                        .offset(y: -36 * (1 - growth))
                        .opacity(growth)
                        Capsule().fill(palette.separator).frame(height: 2)
                        Text(BilansStats.weekdayInitials[index])
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(index >= 5 ? palette.textTertiary : palette.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HolidayWeekView.spoken(days))
    }

    private func token(hasBridge: Bool, isLost: Bool) -> some View {
        Image(systemName: hasBridge ? "plus" : "flag.fill")
            .font(.system(size: size * 0.42, weight: .bold))
            .foregroundStyle(isLost ? palette.textTertiary : palette.accentOn)
            .frame(width: size, height: size)
            .background(isLost ? palette.fill : (hasBridge ? palette.warning : palette.accent), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }

    static func days(_ list: [BLHoliday], calendar: Calendar) -> [[Bool]] {
        var result: [[Bool]] = Array(repeating: [], count: 7)
        for holiday in list {
            result[BilansStats.weekdayIndex(holiday.date, calendar: calendar) - 1].append(BilansStats.bridge(for: holiday.date, calendar: calendar) != nil)
        }
        return result
    }

    /// « 8 en semaine »
    static func inWeek(_ days: [[Bool]]) -> Int { return days.prefix(5).reduce(0) { $0 + $1.count } }

    static func spoken(_ days: [[Bool]]) -> String {
        let bridges: Int = days.joined().filter { $0 }.count
        return "\(inWeek(days)) fériés en semaine, \(DonneesText.plural(bridges, "pont possible", "ponts possibles"))"
    }
}
