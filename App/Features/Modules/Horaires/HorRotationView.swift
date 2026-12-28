import SwiftData
import SwiftUI

/// Des semaines types (A, B…) qui se suivent dans l'ordre de ton choix et préremplissent le planning.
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
    @State private var choosesByHand: Bool = false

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
        let past: [HorWeek] = HorPatternRules.weeks(shifts: LivedShifts.habits(facts, now: Date(), calendar: calendar), before: PlanningRules.shiftWeek(monday, by: 1, calendar: calendar), calendar: calendar)
        if !choosesByHand, let found = HorRotationRules.detect(past, leaves: facts.leaves, calendar: calendar) {
            detected(found)
        } else if past.contains(where: { !$0.slots.isEmpty }) {
            let used: [HorWeek] = Array(past.suffix(cycle))
            PLTHeroScreen(title: "Rotation de planning") {
                cyclePicker
                ToolHeadline(past.count < cycle ? "\(DonneesText.plural(past.count, "semaine", "semaines")) de planning sur \(cycle)" : "\(cycle) semaines qui tournent")
            } content: {
                ForEach(used.indices, id: \.self) { index in
                    weekCard(title: "Semaine\u{00A0}\(HorRotationRules.letter(index))", detail: HorText.week(used[index].monday), slots: used[index].slots)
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

    private func detected(_ found: HorRotation) -> some View {
        return PLTHeroScreen(title: "Rotation de planning") {
            PLTHeroCaption("Ordre reconnu dans ton planning")
            ToolHeadline(WeekCycleRules.headline(found.sequence))
        } content: {
            ForEach(found.weeks.indices, id: \.self) { (index: Int) in
                weekCard(title: WeekCycleRules.weekTitle(index, of: found.weeks.count), detail: nil, slots: found.weeks[index])
            }
            Button("Choisir moi-même") { choosesByHand = true }
                .buttonStyle(.pltText)
        } bar: {
            Button("Créer la rotation") { save(found) }
                .buttonStyle(.pltPrimary)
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
        save(HorRotation(anchor: first.monday, weeks: used.map { $0.slots }))
    }

    private func save(_ next: HorRotation) {
        rotation = next
        HorStores.rotation.save(next)
    }

    private func generate(_ facts: AppFacts) -> some View {
        let next: Date = PlanningRules.shiftWeek(monday, by: 1, calendar: Calendar.current)
        let blocks: [HorBlock] = HorStores.activeBlocks(modules.isActive("blocked_periods"))
        let all: [HorPlanned] = HorRotationRules.generate(rotation, from: next, count: ahead, existing: facts.shifts,
                                                          leaves: facts.leaves, blocks: blocks, now: Date(), calendar: Calendar.current)
        let items: [HorPlanned] = facts.whileHired(all, now: Date(), calendar: Calendar.current)
        let current: Int = HorRotationRules.weekIndex(rotation, monday: monday, calendar: Calendar.current) ?? 0
        let addTitle: String = "Ajouter \(DonneesText.plural(items.count, "créneau", "créneaux"))"
        // Une seule semaine type : ni ordre à régler, ni lettre à changer.
        let alternates: Bool = rotation.weeks.count > 1
        return PLTHeroScreen(title: "Rotation de planning") {
            if alternates {
                PLTHeroCaption("Cette semaine")
                PLTHeroFigure("Semaine \(HorRotationRules.letter(current))")
            } else {
                ToolHeadline(WeekCycleRules.headline(rotation.sequence))
            }
        } content: {
            if alternates { cycleCard }
            choices
            if let result = result { ToolNote(result) }
            ForEach(rotation.weeks.indices, id: \.self) { index in
                weekCard(title: WeekCycleRules.weekTitle(index, of: rotation.weeks.count),
                         detail: alternates && index == current ? "En cours" : nil, slots: rotation.weeks[index])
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

    private var cycleCard: some View {
        let calendar: Calendar = Calendar.current
        let position: Int? = HorRotationRules.weekPosition(rotation, monday: monday, calendar: calendar)
        let lines: [String] = HorRotationRules.upcoming(rotation, after: monday, count: 6, calendar: calendar)
            .map { WeekCycleRules.line($0.monday, letter: $0.index, calendar: calendar) }
        return PLTCard {
            WeekCycleEditor(order: rotation.sequence, letterCount: rotation.weeks.count, current: position,
                            onOrder: { (order: [Int]) in
                                save(HorRotationRules.reordered(rotation, order: order, onMonday: monday, calendar: Calendar.current))
                            },
                            onCurrent: { (value: Int) in reanchor(value) })
            WeekCycleUpcoming(lines: lines)
        }
    }

    private var choices: some View {
        PLTCard {
            PLTStepperRow("Préremplir", valueText: DonneesText.plural(ahead, "semaine", "semaines"), value: $ahead, in: 1...8)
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
            Text(slots.isEmpty ? "Repos" : HorPatternRules.describe(slots).replacingOccurrences(of: " à ", with: "\u{00A0}à\u{00A0}"))
                .font(.subheadline.monospacedDigit())
        }
    }

    private func reanchor(_ position: Int) {
        save(HorRotationRules.anchoring(rotation, week: position, onMonday: monday, calendar: Calendar.current))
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

/// L'ordre du cycle en pastilles : toucher change la lettre, la semaine en cours est remplie et marquée d'un point.
struct WeekCycleEditor: View {
    @Environment(\.palette) private var palette
    let order: [Int]
    /// Nombre de lettres proposées au toucher.
    let letterCount: Int
    /// Position de la semaine en cours. Nil : pas d'alternance.
    let current: Int?
    let onOrder: ([Int]) -> Void
    let onCurrent: (Int) -> Void
    /// Présent : « Sans alternance » est proposé.
    var onNone: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            DOFlowLayout {
                ForEach(order.indices, id: \.self) { (position: Int) in
                    pill(position)
                }
                step("plus", label: "Ajouter une semaine au cycle",
                     isEnabled: order.count < WeekCycleRules.maximumLength) {
                    onOrder(WeekCycleRules.appended(order, letters: letterCount))
                }
                step("minus", label: "Retirer la dernière semaine du cycle", isEnabled: order.count > 1) {
                    onOrder(WeekCycleRules.removedLast(order))
                }
            }
            Menu {
                ForEach(order.indices, id: \.self) { (position: Int) in
                    Button("Cette semaine c'est la \(WeekCycleRules.choice(position, in: order))") { onCurrent(position) }
                }
                if let onNone = onNone {
                    Button("Sans alternance") { onNone() }
                }
            } label: {
                Text(currentTitle)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
            .foregroundStyle(palette.accent)
        }
    }

    private var currentTitle: String {
        guard let current = current, order.indices.contains(current) else { return "Choisir la semaine en cours" }
        return "Cette semaine : \(WeekCycleRules.choice(current, in: order))"
    }

    private func pill(_ position: Int) -> some View {
        let isNow: Bool = position == current
        let name: String = WeekCycleRules.letter(order[position])
        return Button {
            onOrder(WeekCycleRules.toggled(order, at: position, letters: letterCount))
        } label: {
            VStack(spacing: 0) {
                Text(name).font(.headline)
                Circle()
                    .frame(width: 5, height: 5)
                    .opacity(isNow ? 1 : 0)
            }
            .foregroundStyle(isNow ? palette.accentOn : palette.accent)
            .padding(.horizontal, Theme.Spacing.s)
            .frame(minWidth: 44, minHeight: 44)
            .background(isNow ? palette.accent : palette.accentSoft, in: Capsule())
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel("Semaine \(position + 1) sur \(order.count) : \(name)\(isNow ? ", en cours" : "")")
        .accessibilityHint("Change la lettre")
    }

    private func step(_ symbol: String, label: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
                .frame(width: 44, height: 44)
                .background(palette.fill, in: Circle())
        }
        .buttonStyle(.pltTap)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(label)
    }
}

/// Les prochaines semaines : « 28 déc. : B ».
struct WeekCycleUpcoming: View {
    @Environment(\.palette) private var palette
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            ForEach(lines, id: \.self) { (line: String) in
                Text(line)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
