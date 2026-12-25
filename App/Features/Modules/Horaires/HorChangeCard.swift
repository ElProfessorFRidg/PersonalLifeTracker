import SwiftUI

/// Un changement : l'ancien créneau en pointillés, le nouveau qui glisse à sa place.
struct HorChangeCard: View {
    @Environment(\.palette) private var palette
    let track: HorChangeTrack
    let keep: () -> Void
    let undo: () -> Void

    var body: some View {
        PLTCard {
            HStack(alignment: .firstTextBaseline) {
                Text(DonneesText.capitalized(DonneesText.dayTitle(track.day, calendar: Calendar.current))).font(.headline)
                Spacer(minLength: Theme.Spacing.s)
                Text(track.summary).font(.subheadline.weight(.semibold)).foregroundStyle(track.after == nil ? palette.danger : palette.work)
                    .multilineTextAlignment(.trailing)
            }
            HorChangeRail(track: track)
            HStack(spacing: Theme.Spacing.s) {
                Button("Remettre comme avant", action: undo).buttonStyle(.pltText)
                Spacer(minLength: 0)
                Button("OK", action: keep).buttonStyle(.pltText).accessibilityLabel("Garder ce changement")
            }
        }
        .transition(.opacity.combined(with: .move(edge: .trailing)))
    }
}

struct HorChangeRail: View {
    @Environment(\.palette) private var palette
    let track: HorChangeTrack

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            PLTGrow { (growth: Double) in
                GeometryReader { (proxy: GeometryProxy) in
                    ZStack(alignment: .topLeading) {
                        Capsule().fill(palette.fill).frame(height: 4).offset(y: 16)
                        if let before = track.before { ghost(before, width: proxy.size.width, growth: growth) }
                        if let after = track.after { block(after, width: proxy.size.width, growth: growth) }
                    }
                }
            }
            .frame(height: 36)
            HStack {
                if let before = track.before {
                    Text(HorChangeRail.hours(before)).strikethrough().foregroundStyle(palette.textSecondary)
                }
                Spacer(minLength: Theme.Spacing.s)
                if let after = track.after { Text(HorChangeRail.hours(after)).fontWeight(.semibold).foregroundStyle(palette.textPrimary) }
            }
            .font(.subheadline.monospacedDigit())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([track.before.map { "Avant \(HorChangeRail.hours($0))" }, track.after.map { "Maintenant \(HorChangeRail.hours($0))" }]
            .compactMap { $0 }.joined(separator: ", "))
    }

    static func hours(_ range: Range<Int>) -> String {
        return "\(Formatting.clock(minutesFromMidnight: range.lowerBound % 1440)) à \(Formatting.clock(minutesFromMidnight: range.upperBound % 1440))"
    }

    private func ghost(_ range: Range<Int>, width: CGFloat, growth: Double) -> some View {
        let from: Double = track.share(range.lowerBound), to: Double = track.share(range.upperBound)
        let isGone: Bool = track.after == nil
        return RoundedRectangle(cornerRadius: 9, style: .continuous)
            .strokeBorder(isGone ? palette.danger : palette.textTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .overlay {
                // Annulé : le trait se tire d'un bout à l'autre.
                if isGone { Rectangle().fill(palette.danger).frame(height: 2).scaleEffect(x: CGFloat(growth), anchor: .leading).padding(.horizontal, 6) }
            }
            .frame(width: length(from, to, width), height: 36)
            .offset(x: CGFloat(from) * width)
    }

    private func block(_ range: Range<Int>, width: CGFloat, growth: Double) -> some View {
        let start: Range<Int> = track.before ?? range
        let from: Double = mix(track.share(start.lowerBound), track.share(range.lowerBound), growth)
        let to: Double = mix(track.share(start.upperBound), track.share(range.upperBound), growth)
        let isNew: Bool = track.before == nil
        return RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(palette.work)
            .frame(width: length(from, to, width), height: 26)
            .scaleEffect(isNew ? CGFloat(0.4 + 0.6 * growth) : 1)
            .opacity(isNew ? growth : 1)
            .offset(x: CGFloat(from) * width, y: 5)
    }

    private func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { return a + (b - a) * t }

    private func length(_ from: Double, _ to: Double, _ width: CGFloat) -> CGFloat {
        return max(6, CGFloat(to - from) * width)
    }
}
