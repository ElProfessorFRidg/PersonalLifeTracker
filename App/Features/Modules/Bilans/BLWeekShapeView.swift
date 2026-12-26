import SwiftUI

/// Ta semaine type en sept colonnes : l'ancienne en contour, la nouvelle en plein par-dessus.
struct BLWeekShapeView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Minutes de lundi à dimanche.
    let now: [Int]
    let before: [Int]
    let tone: PLTTone

    private static let letters: [String] = ["L", "M", "M", "J", "V", "S", "D"]

    var body: some View {
        let top: Double = Double(max(60, (now + before).max() ?? 60))
        PLTCard {
            HStack(alignment: .bottom, spacing: Theme.Spacing.s) {
                ForEach(0..<7, id: \.self) { (day: Int) in
                    column(now: Double(value(now, day)) / top, before: Double(value(before, day)) / top, letter: BLWeekShapeView.letters[day])
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(BilansStats.weekdayNames[day]), \(Formatting.duration(minutes: value(now, day))), avant \(Formatting.duration(minutes: value(before, day)))")
                }
            }
            legend
        }
    }

    private func value(_ list: [Int], _ day: Int) -> Int { return day < list.count ? list[day] : 0 }

    private func column(now: Double, before: Double, letter: String) -> some View {
        return VStack(spacing: Theme.Spacing.xs) {
            PLTGrow { (growth: Double) in
                ZStack {
                    WeekBar(share: before, inset: 0, isGhost: true).fill(palette.fill)
                    WeekBar(share: now * growth, inset: 5, isGhost: false).fill(tone.chart(palette))
                    WeekBar(share: before, inset: 1, isGhost: true).stroke(palette.textSecondary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
            .frame(height: 120)
            Text(letter).font(.caption.weight(.semibold)).foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var legend: some View {
        let layout: AnyLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs)) : AnyLayout(HStackLayout(spacing: Theme.Spacing.m))
        return layout {
            HStack(spacing: Theme.Spacing.xs) {
                RoundedRectangle(cornerRadius: 3).fill(tone.chart(palette)).frame(width: 12, height: 12)
                Text("Maintenant")
            }
            HStack(spacing: Theme.Spacing.xs) {
                RoundedRectangle(cornerRadius: 3).strokeBorder(palette.textSecondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])).frame(width: 12, height: 12)
                Text("Avant")
            }
        }
        .font(.footnote)
        .foregroundStyle(palette.textSecondary)
        .accessibilityHidden(true)
    }
}

private struct WeekBar: Shape {
    var share: Double
    let inset: Double
    let isGhost: Bool
    var animatableData: Double {
        get { return share }
        set { share = newValue }
    }

    func path(in rect: CGRect) -> Path {
        // Un jour sans rien garde un petit socle, seulement pour la semaine d'avant.
        let height: Double = max(isGhost ? 4 : 0, Double(rect.height) * min(1, max(0, share)))
        let width: Double = Double(rect.width) - inset * 2
        if height < 1 || width < 1 { return Path() }
        let bar: CGRect = CGRect(x: Double(rect.minX) + inset, y: Double(rect.maxY) - height, width: width, height: height)
        return RoundedRectangle(cornerRadius: min(6, height / 2), style: .continuous).path(in: bar)
    }
}
