import SwiftUI

/// Début et fin d'un créneau. Changer le début garde la durée, une fin plus tôt que le début tombe le lendemain.
struct PlanningTimes {
    @Binding var start: Date
    @Binding var end: Date

    var startBinding: Binding<Date> {
        return Binding<Date>(get: { return start }, set: { (picked: Date) in
            let length: TimeInterval = end.timeIntervalSince(start)
            start = picked
            end = picked.addingTimeInterval(length)
        })
    }

    var endBinding: Binding<Date> {
        return Binding<Date>(get: { return end }, set: { (picked: Date) in
            end = PlanningEditRules.end(start: start, time: picked, calendar: PlanningSupport.calendar)
        })
    }

    var endsNextDay: Bool { return !PlanningSupport.calendar.isDate(start, inSameDayAs: end) }
}

/// Les deux grandes cases « Début » et « Fin ».
struct PlanningTimeTiles: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var start: Date
    @Binding var end: Date

    var body: some View {
        let times: PlanningTimes = PlanningTimes(start: $start, end: $end)
        let layout: AnyLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
        return layout {
            tile("Début", selection: times.startBinding)
            tile(times.endsNextDay ? "Fin, le lendemain" : "Fin", selection: times.endBinding)
        }
    }

    private func tile(_ title: String, selection: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .accessibilityHidden(true)
            DatePicker(title, selection: selection, displayedComponents: [.hourAndMinute])
                .labelsHidden()
                .scaleEffect(1.2, anchor: .leading)
                .frame(minHeight: 48)
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
    }
}

/// Le créneau au milieu des autres de sa journée : ses bouts s'étirent, son milieu le déplace.
struct PlanningDayRuler: View {
    @Environment(\.palette) private var palette
    @Binding var start: Date
    @Binding var end: Date
    let activity: ActivityType
    let shifts: [PlannedShift]
    let excluding: UUID?
    /// Le vu et le prévu d'un créneau à confirmer.
    var marks: [Date] = []
    var latest: Date? = nil

    var body: some View {
        let calendar: Calendar = PlanningSupport.calendar
        // Un créneau impossible se corrige dans ses cases, pas ici.
        if end > start && end.timeIntervalSince(start) <= 18 * 3600 {
            PLTDayRuler(day: start, block: DateInterval(start: start, end: end), tone: activity.tone, others: others(calendar), marks: marks, latest: latest,
                        calendar: calendar) { (next: DateInterval) in
                start = next.start
                end = next.end
            }
            .padding(Theme.Spacing.m)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
        }
    }

    private func others(_ calendar: Calendar) -> [PLTDayRuler.Other] {
        return shifts.filter { (one: PlannedShift) -> Bool in one.uid != excluding && one.end > one.start && calendar.isDate(one.start, inSameDayAs: start) }
            .map { PLTDayRuler.Other(interval: DateInterval(start: $0.start, end: $0.end), tone: $0.activity.tone) }
    }
}
