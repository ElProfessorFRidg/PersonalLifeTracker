import SwiftData
import SwiftUI

struct HorPatternView: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.palette) private var palette
    @AppStorage("plt.pattern_detection.tolerance") private var tolerance: Int = 30
    @AppStorage("plt.pattern_detection.rejected") private var rejected: Int = 0
    @State private var weekOffset: Int = 1
    @State private var confirming: Bool = false
    @State private var result: String? = nil

    var body: some View {
        PLTScreen(title: "Mes habitudes de planning") {
            FactsReader { facts in
                content(facts)
            }
        }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let monday: Date = PlanningRules.shiftWeek(PlanningRules.weekStart(for: Date(), calendar: calendar), by: weekOffset, calendar: calendar)
        let weeks: [HorWeek] = HorPatternRules.weeks(shifts: facts.shifts, before: Date(), calendar: calendar)
        if let pattern = HorPatternRules.detect(weeks, tolerance: tolerance), rejected != pattern.period {
            found(pattern, weeks: weeks, monday: monday, facts: facts)
        } else if weeks.count < HorPatternRules.minimumRepeats {
            HorNoPlanningCard(message: "Je ne sais pas encore : il me faut au moins 3 semaines passées de planning.")
        } else {
            PLTCard {
                Text(rejected > 0 ? "Motif rejeté." : "Pas de motif net : tes semaines changent trop.")
                    .font(.headline)
                if rejected > 0 { Button("Le proposer de nouveau") { rejected = 0 }.frame(minHeight: 44) }
            }
        }
        PLTCard {
            Stepper("Tolérance : \(tolerance) min", value: $tolerance, in: 0...120, step: 15)
        }
    }

    @ViewBuilder
    private func found(_ pattern: HorPattern, weeks: [HorWeek], monday: Date, facts: AppFacts) -> some View {
        let slots: [HorSlot] = HorPatternRules.suggestion(weeks, pattern: pattern, monday: monday, calendar: Calendar.current)
        PLTCard {
            Text("\(HorPatternRules.explanation(pattern)) Confiance \(pattern.percent) %.")
                .font(.headline)
            Picker("Semaine", selection: $weekOffset) {
                Text("Cette semaine").tag(0)
                Text("La prochaine").tag(1)
                Text("Dans 2 semaines").tag(2)
            }
            if slots.isEmpty {
                Text("Cette semaine du cycle est sans créneau.").font(.subheadline)
            }
            ForEach(slots, id: \.self) { slot in
                Text(HorPatternRules.describe(slot)).font(.body.monospacedDigit())
            }
            if !slots.isEmpty {
                Button("Ajouter à mon planning") { confirming = true }
                    .buttonStyle(.pltPrimary)
            }
            Button("Ce n'est pas un motif") { rejected = pattern.period }
                .frame(minHeight: 44)
            if let result = result {
                Text(result).font(.footnote).foregroundStyle(palette.textSecondary)
            }
        }
        .confirmationDialog("Ajouter ces créneaux prévus ?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Ajouter") { apply(slots, monday: monday, facts: facts) }
        }
    }

    private func apply(_ slots: [HorSlot], monday: Date, facts: AppFacts) {
        let single: HorRotation = HorRotation(anchor: monday, weeks: [slots])
        let items: [HorPlanned] = HorRotationRules.generate(single, from: monday, count: 1, existing: facts.shifts,
                                                            leaves: facts.leaves, blocks: [], now: Date(), calendar: Calendar.current)
        let added: Int? = HorShiftWriter.add(items, source: "rotation", context: context, undo: undoCenter)
        if let added = added {
            result = added == 0 ? "Rien à ajouter : jours déjà remplis, passés ou en congé." : "\(added) créneau(x) ajouté(s)."
        } else {
            result = "L'enregistrement a échoué."
        }
    }
}
