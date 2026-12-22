import SwiftData
import SwiftUI

/// Des semaines types qui tournent (A, B…) et préremplissent le planning.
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
        FactsReader { facts in
            if rotation.weeks.isEmpty {
                setup(facts)
            } else {
                generate(facts)
            }
        }
        .onAppear { rotation = HorStores.rotation.load(defaultValue: HorRotation(anchor: Date(), weeks: [])) }
    }

    private var monday: Date {
        return PlanningRules.weekStart(for: Date(), calendar: Calendar.current)
    }

    @ViewBuilder
    private func setup(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let past: [HorWeek] = HorPatternRules.weeks(shifts: facts.shifts, before: PlanningRules.shiftWeek(monday, by: 1, calendar: calendar), calendar: calendar)
        if past.contains(where: { !$0.slots.isEmpty }) {
            let used: [HorWeek] = Array(past.suffix(cycle))
            PLTHeroScreen(title: "Rotation de planning") {
                cyclePicker
                ToolHeadline(past.count < cycle ? "\(past.count) semaines de planning sur \(cycle)" : "\(cycle) semaines qui tournent")
            } content: {
                ForEach(used.indices, id: \.self) { index in
                    weekCard(title: "Semaine \(HorRotationRules.letter(index))", detail: HorText.week(used[index].monday), slots: used[index].slots)
                }
                if past.count < cycle { HorImportButton() }
            } bar: {
                Button("Créer la rotation") { create(past) }
                    .buttonStyle(.pltPrimary)
                    .disabled(past.count < cycle)
            }
        } else {
            PLTHeroScreen(title: "Rotation de planning") {
                ToolHeadline("Il faut au moins 2 semaines de planning")
            } content: {
                HorImportButton()
            }
        }
    }

    private var cyclePicker: some View {
        Picker("Longueur du cycle", selection: $cycle) {
            Text("2 semaines").tag(2)
            Text("3 semaines").tag(3)
            Text("4 semaines").tag(4)
        }
        .pickerStyle(.segmented)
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
        let addTitle: String = "Ajouter \(DonneesText.plural(items.count, "créneau", "créneaux"))"
        return PLTHeroScreen(title: "Rotation de planning") {
            PLTHeroCaption("Cette semaine")
            PLTHeroFigure("Semaine \(HorRotationRules.letter(current))")
        } content: {
            choices
            if let result = result { ToolNote(result) }
            ForEach(rotation.weeks.indices, id: \.self) { index in
                weekCard(title: "Semaine \(HorRotationRules.letter(index))", detail: index == current ? "En cours" : nil, slots: rotation.weeks[index])
            }
            Button("Supprimer la rotation", role: .destructive) { delete() }
                .buttonStyle(.pltText)
        } bar: {
            Button(items.isEmpty ? "Rien à ajouter" : addTitle) { confirming = true }
                .buttonStyle(.pltPrimary)
                .disabled(items.isEmpty)
                .confirmationDialog("\(addTitle) à ton planning ?", isPresented: $confirming, titleVisibility: .visible) {
                    Button("Ajouter") { add(items) }
                }
        }
    }

    private var choices: some View {
        PLTCard {
            PLTStepperRow("Préremplir", valueText: DonneesText.plural(ahead, "semaine", "semaines"), value: $ahead, in: 1...8)
            Menu("Changer la semaine en cours") {
                ForEach(rotation.weeks.indices, id: \.self) { index in
                    Button("Cette semaine c'est la \(HorRotationRules.letter(index))") { reanchor(index) }
                }
            }
            .frame(minHeight: 44)
        }
    }

    /// Les jours déjà remplis, en congé ou bloqués ont été écartés par `generate`.
    private func add(_ items: [HorPlanned]) {
        let added: Int? = HorShiftWriter.add(items, source: "rotation", context: context, undo: undoCenter)
        result = added.map { "\(DonneesText.plural($0, "créneau ajouté", "créneaux ajoutés"))." } ?? "L'enregistrement a échoué."
    }

    private func weekCard(title: String, detail: String?, slots: [HorSlot]) -> some View {
        PLTCard {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer(minLength: Theme.Spacing.s)
                Text(detail ?? "")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
            HorMiniWeek(slots: slots)
            Text(slots.isEmpty ? "Repos" : slots.map { HorPatternRules.describe($0) }.joined(separator: "\n"))
                .font(.subheadline.monospacedDigit())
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
