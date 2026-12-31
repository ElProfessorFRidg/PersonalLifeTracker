import SwiftData
import SwiftUI

/// Ce qui se répète dans tes semaines de taf.
struct HorPatternView<Top: View>: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(ModuleStore.self) private var modules
    @AppStorage("plt.pattern_detection.tolerance") private var tolerance: Int = 30
    @AppStorage("plt.pattern_detection.rejected") private var rejected: Int = 0
    @State private var weekOffset: Int = 1
    @State private var result: String? = nil
    private let top: Top

    /// `top` : le choix de la page, au-dessus du chiffre.
    init(@ViewBuilder top: () -> Top) { self.top = top() }

    var body: some View {
        FactsReader { facts in
            content(facts)
        }
        .toolSettings {
            PLTCard {
                PLTStepperRow("Tolérance", valueText: Formatting.duration(minutes: tolerance), value: $tolerance, in: 0...120, step: 15)
            }
        }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let monday: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: Date(), calendar: calendar), by: weekOffset, calendar: calendar)
        let weeks: [HorWeek] = HorPatternRules.weeks(shifts: LivedShifts.habits(facts, now: Date(), calendar: calendar), before: Date(), calendar: calendar)
        if let pattern = HorPatternRules.detect(weeks, tolerance: tolerance), rejected != pattern.period {
            found(pattern, slots: HorPatternRules.suggestion(weeks, pattern: pattern, monday: monday, calendar: calendar), monday: monday, facts: facts)
        } else if weeks.count < HorPatternRules.minimumRepeats {
            PLTHeroScreen(title: "Semaines types") {
                top
                ToolHeadline("Pas assez de semaines")
                PLTSegmentBar(done: weeks.count, total: HorPatternRules.minimumRepeats)
                PLTHeroCaption("\(weeks.count) sur \(HorPatternRules.minimumRepeats) semaines de planning")
            } content: {
                if let last = weeks.last(where: { !$0.slots.isEmpty }) {
                    PLTSectionHeader(title: "Semaine du \(DonneesText.day(last.monday, calendar: calendar))")
                    PLTCard { HorMiniWeek(slots: last.slots) }
                }
                HorImportButton()
            }
        } else {
            PLTHeroScreen(title: "Semaines types") {
                top
                ToolHeadline(rejected > 0 ? "T'as dit non" : "Tes semaines changent tout le temps")
            } content: {
                if rejected > 0 {
                    Button("Regarder à nouveau") { rejected = 0 }.buttonStyle(.pltSecondary)
                } else {
                    HorImportButton()
                }
            }
        }
    }

    private func found(_ pattern: HorPattern, slots: [HorSlot], monday: Date, facts: AppFacts) -> some View {
        let missing: [HorPlanned] = newItems(slots, monday: monday, facts: facts)
        return PLTHeroScreen(title: "Semaines types") {
            top
            PLTHeroFigure("\(pattern.percent) %", suffix: "de confiance")
            PLTHeroCaption(HorPatternRules.explanation(pattern))
        } content: {
            HorWeekPicker(offset: $weekOffset)
            PLTCard {
                HorMiniWeek(slots: slots)
                if slots.isEmpty {
                    Text("Semaine sans créneau.").font(.subheadline)
                }
                ForEach(slots, id: \.self) { slot in
                    Text(HorPatternRules.describe(slot)).font(.body.monospacedDigit())
                }
            }
            if let result = result { ToolNote(result) }
        } bar: {
            Button(missing.isEmpty && !slots.isEmpty ? "Déjà dans ton planning" : "Ajouter à mon planning") { apply(missing) }
                .buttonStyle(.pltPrimary)
                .disabled(missing.isEmpty)
            Button("C'est pas mes horaires") { rejected = pattern.period }
                .buttonStyle(.pltSecondary)
        }
    }

    /// Les créneaux pas encore au planning, hors jours passés et congés.
    private func newItems(_ slots: [HorSlot], monday: Date, facts: AppFacts) -> [HorPlanned] {
        let single: HorRotation = HorRotation(anchor: monday, weeks: [slots])
        let items: [HorPlanned] = HorRotationRules.generate(single, from: monday, count: 1, existing: facts.shifts,
                                         leaves: facts.leaves, blocks: HorStores.activeBlocks(modules.isActive("blocked_periods")), now: Date(), calendar: Calendar.current)
        return facts.whileHired(items, now: Date(), calendar: Calendar.current)
    }

    private func apply(_ items: [HorPlanned]) {
        let added: Int? = HorShiftWriter.add(items, source: "rotation", context: context, undo: undoCenter)
        if let added = added {
            result = added == 0 ? "Rien à ajouter : jours déjà remplis, passés ou en congé." : "\(DonneesText.plural(added, "créneau ajouté", "créneaux ajoutés"))."
        } else {
            result = "L'enregistrement a échoué."
        }
    }
}
