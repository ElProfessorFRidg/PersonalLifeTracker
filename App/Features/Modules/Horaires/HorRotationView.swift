import SwiftData
import SwiftUI

struct HorRotationView: View {
    @Environment(\.modelContext) private var context
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.palette) private var palette
    @State private var rotation: HorRotation = HorRotation(anchor: Date(), weeks: [])
    @State private var cycle: Int = 2
    @State private var ahead: Int = 4
    @State private var confirming: Bool = false
    @State private var result: String? = nil

    var body: some View {
        PLTScreen(title: "Rotation de planning") {
            FactsReader { facts in
                content(facts)
            }
        }
        .onAppear { rotation = HorStores.rotation.load(defaultValue: HorRotation(anchor: Date(), weeks: [])) }
    }

    private var monday: Date {
        return PlanningRules.weekStart(for: Date(), calendar: Calendar.current)
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        if rotation.weeks.isEmpty {
            setup(facts)
        } else {
            generate(facts)
            weeksList
        }
    }

    @ViewBuilder
    private func setup(_ facts: AppFacts) -> some View {
        let past: [HorWeek] = HorPatternRules.weeks(shifts: facts.shifts, before: PlanningRules.shiftWeek(monday, by: 1, calendar: Calendar.current), calendar: Calendar.current)
        if past.contains(where: { !$0.slots.isEmpty }) {
            PLTCard {
                Text("Pars de tes dernières semaines").font(.headline)
                Stepper("Cycle de \(cycle) semaines", value: $cycle, in: 2...4)
                Button("Créer la rotation") { create(past) }
                    .buttonStyle(.pltPrimary)
                    .disabled(past.count < cycle)
                if past.count < cycle {
                    Text("Il me faut \(cycle) semaines de planning.").font(.footnote)
                }
            }
        } else {
            HorNoPlanningCard(message: "Importe au moins 2 semaines, je les reprendrai comme semaines A et B.")
        }
    }

    private func create(_ past: [HorWeek]) {
        // La semaine A est la plus ancienne des semaines reprises ; la dernière est la semaine en cours.
        let used: [HorWeek] = Array(past.suffix(cycle))
        guard let first = used.first else { return }
        rotation = HorRotation(anchor: first.monday, weeks: used.map { $0.slots })
        HorStores.rotation.save(rotation)
    }

    private func generate(_ facts: AppFacts) -> some View {
        let next: Date = PlanningRules.shiftWeek(monday, by: 1, calendar: Calendar.current)
        let blocks: [HorBlock] = HorStores.activeBlocks(modules.isActive("blocked_periods"))
        let items: [HorPlanned] = HorRotationRules.generate(rotation, from: next, count: ahead, existing: facts.shifts,
                                                            leaves: facts.leaves, blocks: blocks, now: Date(), calendar: Calendar.current)
        let current: Int = HorRotationRules.weekIndex(rotation, monday: monday, calendar: Calendar.current) ?? 0
        return PLTCard {
            Text("Cette semaine : semaine \(HorRotationRules.letter(current))").font(.headline)
            Menu("On a décalé : changer") {
                ForEach(rotation.weeks.indices, id: \.self) { index in
                    Button("Cette semaine c'est la \(HorRotationRules.letter(index))") { reanchor(index) }
                }
            }
            .frame(minHeight: 44)
            Stepper("Préremplir \(ahead) semaine(s)", value: $ahead, in: 1...8)
            Text("\(items.count) créneau(x) à ajouter. Les jours déjà remplis, en congé ou bloqués sont laissés tels quels.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
            Button("Ajouter au planning") { confirming = true }
                .buttonStyle(.pltPrimary)
                .disabled(items.isEmpty)
            if let result = result { Text(result).font(.footnote) }
        }
        .confirmationDialog("Ajouter \(items.count) créneau(x) prévus ?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Ajouter") {
                let added: Int? = HorShiftWriter.add(items, source: "rotation", context: context, undo: undoCenter)
                result = added.map { "\($0) créneau(x) ajouté(s)." } ?? "L'enregistrement a échoué."
            }
        }
    }

    private var weeksList: some View {
        PLTCard {
            ForEach(rotation.weeks.indices, id: \.self) { index in
                Text("Semaine \(HorRotationRules.letter(index))").font(.headline)
                if rotation.weeks[index].isEmpty { Text("Repos").font(.subheadline) }
                ForEach(rotation.weeks[index], id: \.self) { slot in
                    Text(HorPatternRules.describe(slot)).font(.subheadline.monospacedDigit())
                }
            }
            Button("Supprimer la rotation", role: .destructive) { delete() }
                .frame(minHeight: 44)
        }
    }

    private func reanchor(_ index: Int) {
        rotation = HorRotationRules.anchoring(rotation, week: index, onMonday: monday, calendar: Calendar.current)
        HorStores.rotation.save(rotation)
    }

    private func delete() {
        let old: HorRotation = rotation
        rotation = HorRotation(anchor: Date(), weeks: [])
        HorStores.rotation.save(rotation)
        undoCenter?.register(message: "Rotation supprimée") {
            HorStores.rotation.save(old)
            rotation = old
        }
    }
}
