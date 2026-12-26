import SwiftUI

/// Sept jours en colonnes, de 8 h à 21 h : ce qui est pris, et les trous. Un toucher réserve, un autre rend.
struct StudyWeekMap: View {
    struct Busy: Equatable {
        let interval: DateInterval
        let tone: PLTTone
    }

    @Environment(\.palette) private var palette
    let days: [Date]
    let busy: [Busy]
    let free: [StudySlot]
    let reserved: [ShiftFact]
    let calendar: Calendar
    let reserve: (StudySlot) -> Void
    let release: (ShiftFact) -> Void

    private static let first: Double = 8
    private static let last: Double = 21
    private static let height: CGFloat = 390

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.xs) {
            hours
            ForEach(days, id: \.self) { (day: Date) in
                VStack(spacing: Theme.Spacing.xs) {
                    head(day)
                    column(day)
                }
            }
        }
    }

    private var hours: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Text(" ").font(.system(size: 13)).frame(height: 34)
            ZStack(alignment: .topTrailing) {
                Color.clear
                ForEach([8, 11, 14, 17, 20], id: \.self) { (hour: Int) in
                    Text("\(hour)")
                        .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                        .offset(y: y(Double(hour)) - (hour == 8 ? 0 : 7))
                }
            }
            .frame(width: 16, height: StudyWeekMap.height)
        }
        .accessibilityHidden(true)
    }

    private func head(_ day: Date) -> some View {
        let isToday: Bool = calendar.isDateInToday(day)
        return VStack(spacing: 0) {
            Text(String(DonneesText.dayTitle(day, calendar: calendar).prefix(1)).uppercased())
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.textSecondary)
            Text("\(calendar.component(.day, from: day))")
                .font(.system(size: 15, weight: isToday ? .heavy : .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(isToday ? palette.study : palette.textPrimary)
        }
        .frame(height: 34)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DonneesText.dayTitle(day, calendar: calendar))
    }

    private func column(_ day: Date) -> some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.fill.opacity(0.5))
            ForEach(Array(busy.filter { calendar.isDate($0.interval.start, inSameDayAs: day) }.enumerated()), id: \.offset) { (_: Int, item: Busy) in
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(item.tone.chart(palette).opacity(0.55))
                    .frame(height: span(item.interval))
                    .offset(y: y(hour(item.interval.start)))
                    .accessibilityHidden(true)
            }
            ForEach(free.filter { calendar.isDate($0.start, inSameDayAs: day) }) { (slot: StudySlot) in
                let interval: DateInterval = DateInterval(start: slot.start, end: slot.end)
                Button { reserve(slot) } label: { FreeBlock(height: span(interval)) }
                    .buttonStyle(.pltTap)
                    .offset(y: y(hour(slot.start)))
                    .transition(.opacity)
                    .accessibilityLabel("Réserver \(DonneesText.dayTitle(day, calendar: calendar)), de \(Formatting.clock(slot.start, calendar: calendar)) à \(Formatting.clock(slot.end, calendar: calendar))")
            }
            ForEach(reserved.filter { calendar.isDate($0.start, inSameDayAs: day) }) { (shift: ShiftFact) in
                let interval: DateInterval = DateInterval(start: shift.start, end: max(shift.start, shift.end))
                Button { release(shift) } label: { ReservedBlock(start: Formatting.clock(shift.start, calendar: calendar), height: span(interval)) }
                    .buttonStyle(.pltTap)
                    .offset(y: y(hour(shift.start)))
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                    .accessibilityLabel("Révision réservée à \(Formatting.clock(shift.start, calendar: calendar)), annuler")
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: StudyWeekMap.height, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: Repères

    private func hour(_ date: Date) -> Double {
        let parts: DateComponents = calendar.dateComponents([.hour, .minute], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    }

    private func y(_ hour: Double) -> CGFloat {
        let share: Double = (min(StudyWeekMap.last, max(StudyWeekMap.first, hour)) - StudyWeekMap.first) / (StudyWeekMap.last - StudyWeekMap.first)
        return CGFloat(share) * StudyWeekMap.height
    }

    private func span(_ interval: DateInterval) -> CGFloat {
        let end: Double = hour(interval.start) + interval.duration / 3600
        return max(0, y(end) - y(hour(interval.start)))
    }

    private struct FreeBlock: View {
        @Environment(\.palette) private var palette
        let height: CGFloat

        var body: some View {
            let shape: RoundedRectangle = RoundedRectangle(cornerRadius: 7, style: .continuous)
            shape.fill(palette.studySoft.opacity(0.35))
                .overlay { shape.strokeBorder(palette.study.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])) }
                .overlay { Image(systemName: "plus").font(.system(size: 13, weight: .bold)).foregroundStyle(palette.study) }
                .padding(.horizontal, 1)
                .frame(height: max(1, height))
                .contentShape(Rectangle())
        }
    }

    private struct ReservedBlock: View {
        @Environment(\.palette) private var palette
        let start: String
        let height: CGFloat

        var body: some View {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(palette.chartStudy)
                .overlay(alignment: .top) {
                    VStack(spacing: 2) {
                        Text(start).font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit()).minimumScaleFactor(0.7).lineLimit(1)
                        if height > 44 { Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)) }
                    }
                    .foregroundStyle(palette.surface)
                    .padding(.top, 5)
                }
                .padding(.horizontal, 1)
                .frame(height: max(1, height))
                .contentShape(Rectangle())
        }
    }
}
