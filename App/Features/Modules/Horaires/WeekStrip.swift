import SwiftUI

/// Une semaine en sept petites barres : le prévu en contour, le fait en plein.
struct WeekStrip: View {
    @Environment(\.palette) private var palette
    let planned: [Int]
    let done: [Int]
    /// La plus longue journée du mois : toutes les semaines gardent la même échelle.
    let top: Int

    static let size: CGSize = CGSize(width: 98, height: 40)

    var body: some View {
        PLTGrow { (growth: Double) in
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<7, id: \.self) { (day: Int) in column(day, growth: growth) }
            }
        }
        .frame(width: WeekStrip.size.width, height: WeekStrip.size.height, alignment: .bottom)
        .accessibilityHidden(true)
    }

    static func share(_ minutes: Int, top: Int) -> Double {
        return min(1, Double(max(0, minutes)) / Double(max(1, top)))
    }

    private func height(_ list: [Int], _ day: Int) -> CGFloat {
        guard list.indices.contains(day), list[day] > 0 else { return 0 }
        return max(5, CGFloat(WeekStrip.share(list[day], top: top)) * WeekStrip.size.height)
    }

    private func column(_ day: Int, growth: Double) -> some View {
        let plan: CGFloat = height(planned, day)
        let real: CGFloat = height(done, day)
        return ZStack(alignment: .bottom) {
            if plan == 0 && real == 0 {
                Capsule().fill(palette.fill).frame(height: 3)
            }
            if real > 0 { RoundedRectangle(cornerRadius: 3, style: .continuous).fill(palette.chartWork).frame(height: real * CGFloat(growth)) }
            if plan > 0 { RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(palette.work, lineWidth: 1.5).frame(height: plan) }
        }
        .frame(width: 10)
    }
}
