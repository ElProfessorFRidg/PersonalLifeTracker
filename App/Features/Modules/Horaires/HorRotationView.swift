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
            let used: [HorWeek] = Array(past.suffix(cycle))
            Picker("Longueur du cycle", selection: $cycle) {
                Text("2 semaines").tag(2)
                Text("3 semaines").tag(3)
                Text("4 semaines").tag(4)
            }
            .pickerStyle(.segmented)
            PLTSectionHeader(title: "Modèle")
            ForEach(used.indices, id: \.self) { index in
                weekCard(title: "Semaine \(HorRotationRules.letter(index)) : \(HorText.week(used[index].monday).lowercased())", slots: used[index].slots)
            }
            if past.count < cycle {
                Text("\(past.count) semaines de planning sur \(cycle).").font(.subheadline)
            }
            Button("Créer la rotation") { create(past) }
                .buttonStyle(.pltPrimary)
                .disabled(past.count < cycle)
        } else {
            HorNoPlanningCard(message: "Il faut au moins 2 semaines de planning.")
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
            Menu("Changer la semaine en cours") {
                ForEach(rotation.weeks.indices, id: \.self) { index in
                    Button("Cette semaine c'est la \(HorRotationRules.letter(index))") { reanchor(index) }
                }
            }
            .frame(minHeight: 44)
            PLTStepperRow("Préremplir", valueText: DonneesText.plural(ahead, "semaine", "semaines"), value: $ahead, in: 1...8)
            Text("Jours déjà remplis, en congé ou bloqués : inchangés.")
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
            Button(items.isEmpty ? "Rien à ajouter" : "Ajouter \(DonneesText.plural(items.count, "créneau", "créneaux"))") { confirming = true }
                .buttonStyle(.pltPrimary)
                .disabled(items.isEmpty)
            if let result = result { Text(result).font(.footnote) }
        }
        .confirmationDialog("Ajouter \(DonneesText.plural(items.count, "créneau", "créneaux")) à ton planning ?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Ajouter") {
                let added: Int? = HorShiftWriter.add(items, source: "rotation", context: context, undo: undoCenter)
                result = added.map { "\(DonneesText.plural($0, "créneau ajouté", "créneaux ajoutés"))." } ?? "L'enregistrement a échoué."
            }
        }
    }

    @ViewBuilder
    private var weeksList: some View {
        ForEach(rotation.weeks.indices, id: \.self) { index in
            weekCard(title: "Semaine \(HorRotationRules.letter(index))", slots: rotation.weeks[index])
        }
        Button("Supprimer la rotation", role: .destructive) { delete() }
            .buttonStyle(.pltText)
    }

    private func weekCard(title: String, slots: [HorSlot]) -> some View {
        PLTCard {
            Text(title).font(.headline)
            if slots.isEmpty { Text("Repos").font(.subheadline) }
            ForEach(slots, id: \.self) { slot in
                Text(HorPatternRules.describe(slot)).font(.subheadline.monospacedDigit())
            }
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
