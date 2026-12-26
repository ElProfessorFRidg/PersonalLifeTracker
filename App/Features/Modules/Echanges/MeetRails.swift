import SwiftUI

/// Une journée, une ligne par personne. Les heures prises arrivent des deux côtés, puis le moment libre s'allume.
struct MeetRails: View {
    struct Person: Equatable, Identifiable {
        let id: Int
        let name: String
        let busy: UInt32
    }

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @State private var isIn: Bool = false
    let people: [Person]
    let slot: MeetSlot

    private static let row: CGFloat = 30
    private static let gap: CGFloat = 8

    var body: some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        let isShown: Bool = isIn || isStill
        let height: CGFloat = CGFloat(people.count) * (MeetRails.row + MeetRails.gap) - MeetRails.gap
        return HStack(alignment: .top, spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: MeetRails.gap) {
                ForEach(people) { (person: Person) in
                    Text(person.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(height: MeetRails.row)
                }
            }
            .frame(maxWidth: 72, alignment: .leading)
            VStack(spacing: Theme.Spacing.xs) {
                GeometryReader { (box: GeometryProxy) in
                    let unit: CGFloat = box.size.width / CGFloat(MeetCode.slots)
                    ZStack(alignment: .topLeading) {
                        ForEach(people) { (person: Person) in
                            line(person, unit: unit)
                                .offset(x: isShown ? 0 : (person.id % 2 == 0 ? -box.size.width : box.size.width))
                                .animation(isStill ? nil : .spring(duration: 0.55, bounce: 0.12).delay(Double(person.id) * 0.06), value: isIn)
                                .offset(y: CGFloat(person.id) * (MeetRails.row + MeetRails.gap))
                        }
                    }
                    .frame(width: box.size.width, height: height, alignment: .topLeading)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    band(unit: unit, height: height)
                        .scaleEffect(y: isShown ? 1 : 0)
                        .opacity(isShown ? 1 : 0)
                        .animation(isStill ? nil : .spring(duration: 0.5, bounce: 0.35).delay(0.45), value: isIn)
                }
                .frame(height: height)
                hours
            }
        }
        .onAppear { isIn = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Libres ensemble \(MeetUp.hoursText(slot))")
    }

    private func line(_ person: Person, unit: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(palette.fill.opacity(0.6))
            ForEach(MeetRails.runs(person.busy), id: \.lowerBound) { (run: Range<Int>) in
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(palette.textSecondary.opacity(0.55))
                    .frame(width: CGFloat(run.count) * unit)
                    .offset(x: CGFloat(run.lowerBound) * unit)
            }
        }
        .frame(height: MeetRails.row)
    }

    private func band(unit: CGFloat, height: CGFloat) -> some View {
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return shape.fill(palette.success.opacity(0.28))
            .overlay { shape.strokeBorder(palette.success, lineWidth: 2) }
            .frame(width: CGFloat(slot.to - slot.from) * unit, height: height + 10)
            .offset(x: CGFloat(slot.from) * unit, y: -5)
    }

    private var hours: some View {
        HStack {
            ForEach([8, 12, 16, 20, 24], id: \.self) { (hour: Int) in
                Text("\(hour)")
                if hour < 24 { Spacer(minLength: 0) }
            }
        }
        .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
        .foregroundStyle(palette.textSecondary)
        .padding(.top, 2)
    }

    /// Les demi-heures prises qui se suivent, en un seul bloc.
    static func runs(_ mask: UInt32) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var start: Int? = nil
        for slot in 0...MeetCode.slots {
            let isBusy: Bool = slot < MeetCode.slots && mask & (1 << UInt32(slot)) != 0
            if isBusy { start = start ?? slot } else if let from = start {
                result.append(from..<slot)
                start = nil
            }
        }
        return result
    }
}
