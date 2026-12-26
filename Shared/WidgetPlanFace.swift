import SwiftUI

/// Le planning des sept prochains jours. Petit : les prochains créneaux. Moyen et grand : une colonne par jour.
struct WidgetPlanFace: View {
    enum Size { case small, medium, large }

    let slots: [WidgetSnapshot.Slot]
    let now: Date
    let calendar: Calendar
    let size: Size

    private var palette: Palette { return Theme.dark }

    var body: some View {
        if size == .small {
            next
        } else {
            week(WidgetPlan.make(slots, now: now, calendar: calendar))
        }
    }

    // MARK: Petit

    private var next: some View {
        let coming: [WidgetSnapshot.Slot] = Array(slots.filter { $0.end > now }.prefix(3))
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if coming.isEmpty {
                Text(WidgetTexts.nothingPlanned)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
            }
            ForEach(coming, id: \.start) { (slot: WidgetSnapshot.Slot) in
                HStack(spacing: Theme.Spacing.s) {
                    Capsule().fill(color(slot.activity)).frame(width: 4, height: 32)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(WidgetTexts.day(slot.start, now: now, calendar: calendar))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.textSecondary)
                        Text("\(Formatting.clock(slot.start, calendar: calendar)) à \(Formatting.clock(slot.end, calendar: calendar))")
                            .font(.system(.subheadline, design: .rounded).weight(.bold).monospacedDigit())
                            .foregroundStyle(palette.textPrimary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: Sept colonnes

    private func week(_ plan: WidgetPlan) -> some View {
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            totals(plan)
            HStack(spacing: size == .large ? 6 : 5) {
                ForEach(Array(plan.days.enumerated()), id: \.offset) { (index: Int, day: WidgetPlan.Day) in
                    VStack(spacing: Theme.Spacing.xs) {
                        VStack(spacing: 0) {
                            Text(day.letter).font(.system(size: 10, weight: .semibold)).foregroundStyle(palette.textSecondary)
                            Text("\(day.number)")
                                .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(index == 0 ? palette.textPrimary : palette.textSecondary)
                        }
                        column(day, plan: plan, isToday: index == 0)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    @ViewBuilder
    private func totals(_ plan: WidgetPlan) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            if plan.workMinutes == 0 && plan.studyMinutes == 0 {
                Text(WidgetTexts.nothingPlanned)
            }
            if plan.workMinutes > 0 { total("Taf", plan.workMinutes, .work) }
            if plan.studyMinutes > 0 { total("Cours", plan.studyMinutes, .education) }
        }
        .font(.system(size == .large ? .headline : .footnote, design: .rounded).weight(.bold))
        .foregroundStyle(palette.textPrimary)
        .lineLimit(1)
    }

    private func total(_ title: String, _ minutes: Int, _ activity: ActivityType) -> some View {
        return HStack(spacing: Theme.Spacing.xs) {
            Circle().fill(color(activity)).frame(width: 8, height: 8)
            Text("\(title) \(WidgetTexts.hours(minutes))")
        }
    }

    private func column(_ day: WidgetPlan.Day, plan: WidgetPlan, isToday: Bool) -> some View {
        return GeometryReader { (proxy: GeometryProxy) in
            let hour: CGFloat = proxy.size.height / CGFloat(max(1, plan.to - plan.from))
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(palette.textPrimary.opacity(isToday ? 0.16 : 0.07))
                ForEach(Array(day.blocks.enumerated()), id: \.offset) { (_: Int, block: WidgetPlan.Block) in
                    let height: CGFloat = max(6, CGFloat(block.to - block.from) * hour)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(color(block.activity))
                        .overlay(alignment: .top) {
                            if size == .large && height >= 30 {
                                Text(Formatting.clock(hour: block.from))
                                    .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(palette.background)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .padding(.top, 5)
                                    .padding(.horizontal, 2)
                            }
                        }
                        .frame(height: height)
                        .offset(y: CGFloat(block.from - plan.from) * hour)
                }
            }
        }
    }

    private var spoken: String {
        let coming: [WidgetSnapshot.Slot] = Array(slots.filter { $0.end > now }.prefix(6))
        if coming.isEmpty { return WidgetTexts.nothingPlanned }
        return coming.map { "\($0.activity.title) \(WidgetTexts.when($0.start, now: now, calendar: calendar))" }.joined(separator: ", ")
    }

    private func color(_ activity: ActivityType) -> Color {
        switch activity {
        case .work: return palette.chartWork
        case .education: return palette.chartStudy
        case .shopping: return palette.chartErrand
        case .personal, .travel, .unknown: return palette.textSecondary
        }
    }
}
