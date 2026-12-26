import SwiftUI

/// Le prochain rendez-vous en très grand : le jour, dans combien de temps, les heures. Le même sur Planning et sur l'Accueil.
struct NextSlotHeadline: View {
    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 52
    let title: String
    let note: String
    let start: Date
    /// Nil en service sans créneau prévu : la fin n'est pas connue.
    let end: Date?
    let activity: ActivityType
    let detail: String
    let calendar: Calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            (Text(title).fontWeight(.semibold).foregroundStyle(palette.textPrimary) + Text(" \(note)").foregroundStyle(palette.textSecondary))
                .font(.system(.body, design: .rounded))
            hours
            Text(detail)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var hours: some View {
        let points: CGFloat = min(size, 76)
        let big: Font = .system(size: points, weight: .heavy, design: .rounded).monospacedDigit()
        let small: Font = .system(size: points * 0.44, weight: .medium, design: .rounded)
        var text: Text = Text(Formatting.clock(start, calendar: calendar)).font(big)
        if let end = end {
            text = text + Text(" à ").font(small).foregroundStyle(palette.textSecondary) + Text(Formatting.clock(end, calendar: calendar)).font(big)
        }
        return text
            .foregroundStyle(activity.tone.color(palette))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }
}
