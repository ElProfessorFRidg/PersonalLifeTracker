import SwiftUI

/// Les personnes que tu as dépannées : leur tête monte aussi haut que tes heures pour elles.
struct RescueWall: View {
    @Environment(\.palette) private var palette
    let rescues: [EchSwapRules.Rescue]

    private static let tallest: Double = 120

    var body: some View {
        if !rescues.isEmpty {
            PLTCard {
                PLTGrow { (growth: Double) in
                    HStack(alignment: .bottom, spacing: Theme.Spacing.s) {
                        ForEach(rescues) { (one: EchSwapRules.Rescue) in column(one, growth: growth) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func height(_ one: EchSwapRules.Rescue) -> CGFloat {
        let most: Int = max(1, rescues.map { $0.minutes }.max() ?? 1)
        return CGFloat(max(18, RescueWall.tallest * Double(one.minutes) / Double(most)))
    }

    private func column(_ one: EchSwapRules.Rescue, growth: Double) -> some View {
        VStack(spacing: Theme.Spacing.xs) {
            TeamFace(name: one.name, isMe: false, side: 40)
            UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 3, bottomTrailingRadius: 3, topTrailingRadius: 10)
                .fill(TeamFace.color(one.name))
                .frame(maxWidth: 56)
                .frame(height: height(one) * CGFloat(growth))
            Text(one.name).font(.footnote.weight(.semibold)).foregroundStyle(palette.textPrimary).lineLimit(1).minimumScaleFactor(0.6)
            Text(Formatting.duration(minutes: one.minutes)).font(.footnote.monospacedDigit()).foregroundStyle(palette.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(one.name), \(DonneesText.plural(one.count, "remplacement", "remplacements")), \(Formatting.duration(minutes: one.minutes))")
    }
}
