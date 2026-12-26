import SwiftUI
import SwiftData

/// Copie explicite d'une semaine vers une ou plusieurs autres. Rien n'est effacé, rien n'est doublé.
struct PlanningCopyView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query private var allShifts: [PlannedShift]

    private let sourceWeekStart: Date
    /// Semaine à montrer une fois la copie faite.
    private let onCopied: (Date) -> Void
    @State private var targetDate: Date
    @State private var weekCount: Int = 1
    @State private var isDone: Bool = false

    init(sourceWeekStart: Date, onCopied: @escaping (Date) -> Void = { _ in }) {
        _allShifts = Query(FetchDescriptor<PlannedShift>.since(min(sourceWeekStart, PlanningSupport.calendar.startOfDay(for: Date())).addingTimeInterval(-60 * 86_400)))
        self.sourceWeekStart = sourceWeekStart
        self.onCopied = onCopied
        let next: Date = PlanningRules.shiftWeek(sourceWeekStart, by: 1, calendar: PlanningSupport.calendar)
        _targetDate = State(initialValue: next)
    }

    private var calendar: Calendar { return PlanningSupport.calendar }
    private var targetWeekStart: Date { return PlanningRules.weekStart(for: targetDate, calendar: calendar) }

    private var targets: [Date] {
        return (0..<weekCount).map { (i: Int) -> Date in PlanningRules.shiftWeek(targetWeekStart, by: i, calendar: calendar) }
    }

    private var plan: PlanningCopyPlan {
        return PlanningEditRules.copyPlan(slots: allShifts.map { $0.planSlot }, from: sourceWeekStart, to: targets, calendar: calendar)
    }

    private var targetTitle: String {
        guard let last = targets.last, weekCount > 1 else {
            return PlanningWeekRules.shortTitle(weekStart: targetWeekStart, calendar: calendar)
        }
        let end: Date = calendar.date(byAdding: .day, value: 6, to: last) ?? last
        return "\(ArgentPeriod.dayText(targetWeekStart, calendar: calendar)) au \(ArgentPeriod.dayText(end, calendar: calendar))"
    }

    var body: some View {
        let current: PlanningCopyPlan = plan
        let count: Int = current.items.count
        return PlanningFormSheet(title: "Copier la semaine",
                                 actionTitle: count == 0 ? "Rien à copier" : "Copier \(DonneesText.plural(count, "créneau", "créneaux"))",
                                 isEnabled: count > 0 && !isDone, action: { copy() }) {
            PLTCard {
                week("Semaine à copier", title: PlanningWeekRules.shortTitle(weekStart: sourceWeekStart, calendar: calendar))
                DODivider()
                week("Copier vers", title: targetTitle)
                DatePicker("Semaine", selection: $targetDate, displayedComponents: [.date])
                    .datePickerStyle(.graphical)
                PLTStepperRow("Répéter", valueText: DonneesText.plural(weekCount, "semaine", "semaines"), value: $weekCount, in: 1...12)
            }
            if targetWeekStart == sourceWeekStart && weekCount == 1 {
                PLTBanner(kind: .error, title: "Choisis une autre semaine")
            } else if current.skipped > 0 {
                PLTBanner(kind: .info, title: count == 0 ? "Tout y est déjà" : "\(DonneesText.plural(current.skipped, "créneau", "créneaux")) déjà là, pas copié\(current.skipped > 1 ? "s" : "")")
            }
        }
    }

    private func week(_ label: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            Text(title)
                .font(.system(.title2, design: .rounded).weight(.bold))
                .foregroundStyle(palette.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    private func copy() {
        if isDone { return }
        isDone = true
        PlanningActions.copyWeek(allShifts, from: sourceWeekStart, to: targets, context: context, undo: undoCenter)
        onCopied(targets.first(where: { $0 != sourceWeekStart }) ?? targetWeekStart)
        dismiss()
    }
}
