import SwiftUI

/// La journée sur une ligne : ce qui l'occupe déjà, et le créneau à étirer par ses poignées ou à déplacer d'un bloc.
struct PLTDayRuler: View {
    struct Other: Equatable {
        let interval: DateInterval
        let tone: PLTTone
    }

    @Environment(\.palette) private var palette
    let day: Date
    let block: DateInterval
    let tone: PLTTone
    let others: [Other]
    /// Heures qui attirent : le prévu, en plus des voisins.
    var marks: [Date] = []
    /// Une session passée ne finit pas dans le futur.
    var latest: Date? = nil
    let calendar: Calendar
    let onMove: (DateInterval) -> Void

    /// La ligne ne bouge pas pendant le geste.
    @State private var held: (grip: DayRuler.Grip, ruler: DayRuler, block: DateInterval)? = nil

    private static let height: CGFloat = 62
    private static let grip: CGFloat = 44

    var body: some View {
        let ruler: DayRuler = held?.ruler ?? DayRuler(day: day, block: block, others: others.map { $0.interval }, calendar: calendar)
        VStack(spacing: Theme.Spacing.xs) {
            GeometryReader { (proxy: GeometryProxy) in
                let width: CGFloat = proxy.size.width
                let left: CGFloat = width * ruler.position(block.start)
                let right: CGFloat = width * ruler.position(block.end)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.fill)
                    ForEach(Array(others.enumerated()), id: \.offset) { (_: Int, other: Other) in
                        let from: CGFloat = width * ruler.position(other.interval.start)
                        let to: CGFloat = width * ruler.position(other.interval.end)
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(other.tone.chart(palette).opacity(0.45))
                            .frame(width: max(3, to - from), height: PLTDayRuler.height - 28)
                            .offset(x: from, y: 14)
                    }
                    bar(width: max(14, right - left))
                        .offset(x: left)
                    // Les poignées débordent dehors quand le créneau est court : le milieu garde toujours sa place.
                    let inset: CGFloat = min(PLTDayRuler.grip / 2, (right - left) / 3)
                    area(.whole, ruler: ruler, width: width).frame(width: max(1, right - left - 2 * inset)).offset(x: left + inset)
                    area(.start, ruler: ruler, width: width).frame(width: PLTDayRuler.grip).offset(x: left + inset - PLTDayRuler.grip)
                    area(.end, ruler: ruler, width: width).frame(width: PLTDayRuler.grip).offset(x: right - inset)
                }
                .pltAnimation(.snappy(duration: 0.18), value: block)
            }
            .frame(height: PLTDayRuler.height)
            labels(ruler)
        }
        .sensoryFeedback(.selection, trigger: block) { (_: DateInterval, _: DateInterval) in held != nil }
        // Les mêmes heures se règlent dessous, avec leurs mots.
        .accessibilityHidden(true)
    }

    private func bar(width: CGFloat) -> some View {
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return shape.fill(tone.chart(palette))
            .overlay(alignment: .leading) { handle.padding(.leading, 5) }
            .overlay(alignment: .trailing) { handle.padding(.trailing, 5) }
            .frame(width: width, height: PLTDayRuler.height - 12)
            .offset(y: 6)
            .shadow(color: .black.opacity(held == nil ? 0 : 0.25), radius: 8, y: 3)
    }

    private var handle: some View {
        Capsule().fill(palette.surface.opacity(0.9)).frame(width: 4, height: 24)
    }

    private func area(_ grip: DayRuler.Grip, ruler: DayRuler, width: CGFloat) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .frame(height: PLTDayRuler.height)
            .pltDrag { (distance: CGFloat, velocity: CGFloat?) in
                let start: (grip: DayRuler.Grip, ruler: DayRuler, block: DateInterval) = held ?? (grip: grip, ruler: ruler, block: block)
                if held == nil { held = start }
                let near: [Date] = others.flatMap { [$0.interval.start, $0.interval.end] } + marks
                let next: DateInterval = start.ruler.moved(start.grip, from: start.block, distance: Double(distance), width: Double(width), marks: near, latest: latest)
                if next != block { onMove(next) }
                if velocity != nil { held = nil }
            }
    }

    private func labels(_ ruler: DayRuler) -> some View {
        GeometryReader { (proxy: GeometryProxy) in
            ForEach(ruler.hours(calendar: calendar), id: \.self) { (hour: Date) in
                Text("\(calendar.component(.hour, from: hour)) h")
                    .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize()
                    .position(x: proxy.size.width * ruler.position(hour), y: 8)
            }
        }
        .frame(height: 16)
    }
}
