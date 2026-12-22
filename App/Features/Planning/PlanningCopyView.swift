import SwiftUI
import SwiftData

/// Copie explicite d'une semaine vers une autre. Rien n'est effacé : la copie s'ajoute.
struct PlanningCopyView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \PlannedShift.start) private var allShifts: [PlannedShift]

    private let sourceWeekStart: Date
    @State private var targetDate: Date

    init(sourceWeekStart: Date) {
        self.sourceWeekStart = sourceWeekStart
        let next: Date = PlanningRules.shiftWeek(sourceWeekStart, by: 1, calendar: PlanningSupport.calendar)
        _targetDate = State(initialValue: next)
    }

    private var calendar: Calendar { return PlanningSupport.calendar }
    private var targetWeekStart: Date { return PlanningRules.weekStart(for: targetDate, calendar: calendar) }

    private func shifts(inWeek start: Date) -> [PlannedShift] {
        let end: Date = PlanningRules.shiftWeek(start, by: 1, calendar: calendar)
        return allShifts.filter { $0.start >= start && $0.start < end }
    }

    var body: some View {
        let sources: [PlannedShift] = shifts(inWeek: sourceWeekStart)
        let existing: Int = shifts(inWeek: targetWeekStart).count
        let sameWeek: Bool = targetWeekStart == sourceWeekStart

        return PlanningFormSheet(title: "Copier la semaine",
                                 actionTitle: "Copier \(DonneesText.plural(sources.count, "créneau", "créneaux"))",
                                 isEnabled: !sameWeek && !sources.isEmpty, action: { copy(sources) }) {
            PLTCard {
                week("Semaine à copier", start: sourceWeekStart, detail: DonneesText.plural(sources.count, "créneau", "créneaux"))
                DODivider()
                week("Copier vers", start: targetWeekStart, detail: nil)
                DatePicker("Semaine", selection: $targetDate, displayedComponents: [.date])
                    .datePickerStyle(.graphical)
            }
            if sameWeek {
                PLTBanner(kind: .error, title: "Choisis une autre semaine")
            } else if existing > 0 {
                PLTBanner(kind: .warning, title: "Déjà \(DonneesText.plural(existing, "créneau", "créneaux")) cette semaine-là",
                          message: "La copie s'ajoute, rien n'est effacé.")
            }
        }
    }

    private func week(_ title: String, start: Date, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(detail.map { "\(title), \($0)" } ?? title)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            Text(PlanningWeekRules.shortTitle(weekStart: start, calendar: calendar))
                .font(.system(.title2, design: .rounded).weight(.bold))
                .foregroundStyle(palette.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    private func copy(_ sources: [PlannedShift]) {
        let store: ModelContext = context
        var ids: [UUID] = []
        for s in sources {
            let copied: [PlanSlot] = PlanningRules.copyWeek(slots: [s.planSlot],
                                                            fromWeekStart: sourceWeekStart,
                                                            toWeekStart: targetWeekStart,
                                                            calendar: calendar)
            if let slot = copied.first {
                let created: PlannedShift = PlannedShift(start: slot.start, end: slot.end, activity: s.activity,
                                                         placeUID: s.placeUID, employerUID: s.employerUID,
                                                         source: "manual", note: s.note)
                store.insert(created)
                ids.append(created.uid)
            }
        }
        store.saveOrReport()
        undoCenter?.register(message: DonneesText.plural(ids.count, "créneau copié", "créneaux copiés")) {
            for id in ids {
                if let copy = PlanningActions.shift(id, context: store) { store.delete(copy) }
            }
            store.saveOrReport()
        }
        dismiss()
    }
}
