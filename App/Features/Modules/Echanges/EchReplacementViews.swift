import SwiftUI

/// Remplacements comptés : le mois en grand, la liste, l'ajout en bas.
struct EchReplacementView: View {
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(ModuleStore.self) private var modules
    @State private var note: String? = nil
    @State private var items: [EchReplacement] = []
    @State private var date: Date = Date()
    @State private var length: Int = 240
    @State private var isAdding: Bool = false
    @AppStorage(SessionReplacementRow.declinedKey) private var declined: String = ""
    @State private var forWhom: String = ""
    @State private var askedBy: String = ""
    @State private var reason: String = ""
    @State private var edited: EchReplacement? = nil

    var body: some View {
        FactsReader { facts in
            content(facts)
        }
        .onAppear { items = EchStores.replacements.load(defaultValue: []) }
        .sheet(isPresented: $isAdding) {
            ToolSheet("Remplacement", close: "Annuler") { form }
                .scrollDismissesKeyboard(.interactively)
                .onDisappear {
                    if edited != nil {
                        forWhom = ""
                        reason = ""
                    }
                    edited = nil
                }
        }
    }

    private func content(_ facts: AppFacts) -> some View {
        let month: DateInterval = FactPeriods.month(Date(), calendar: Calendar.current)
        let total: Int = items.reduce(0) { $0 + $1.minutes }
        return PLTHeroScreen(title: "Remplacements") {
            if items.isEmpty {
                ToolHeadline("Aucun remplacement")
            } else {
                PLTHeroFigure(Formatting.duration(minutes: EchSwapRules.replacementMinutes(items, in: month)), suffix: "ce mois")
                PLTHeroCaption("\(Formatting.duration(minutes: total)) au total")
            }
        } content: {
            if let note = note { ToolNote(note) }
            RescueWall(rescues: EchSwapRules.rescues(items))
            history
            recent(facts)
        } bar: {
            DOAddButton(title: "Ajouter un remplacement") { isAdding = true }
        }
    }

    @ViewBuilder
    private func recent(_ facts: AppFacts) -> some View {
        let marked: Set<UUID> = Set(items.compactMap { $0.sourceID })
        let since: Date = Date().addingTimeInterval(-14 * 86_400)
        let list: [SessionFact] = Array(facts.sessions.filter { (s: SessionFact) -> Bool in
            guard s.activity == .work, s.start >= since, let end = s.end, !marked.contains(s.id), !declined.contains(s.id.uuidString) else { return false }
            return EchSwapRules.isOffPlan(start: s.start, end: end, shifts: facts.shifts, calendar: Calendar.current)
        }.suffix(5).reversed())
        if !list.isEmpty {
            PLTSectionHeader(title: "C'était un remplacement ?")
            PLTListGroup {
                ForEach(list) { s in
                    PLTRow(symbol: "plus", title: DonneesText.capitalized(DonneesText.nearDay(s.start, calendar: Calendar.current)),
                           value: Formatting.duration(minutes: minutes(s, facts: facts)),
                           showsSeparator: s.id != list.last?.id,
                           action: { add(EchReplacement(date: s.start, minutes: minutes(s, facts: facts), sourceID: s.id)) })
                        .accessibilityHint("Compter comme remplacement")
                }
            }
        }
    }

    private func minutes(_ s: SessionFact, facts: AppFacts) -> Int {
        return s.countedMinutes(base: facts.base, now: Date(), calendar: Calendar.current)
    }

    private var form: some View {
        PLTCard {
            DatePicker("Jour", selection: $date, displayedComponents: .date)
            PLTStepperRow("Durée", valueText: Formatting.duration(minutes: length), value: $length, in: 30...960, step: 30)
            PLTTextField("Pour qui (facultatif)", text: $forWhom).textFieldStyle(.plt)
            EchNamePills(name: $forWhom)
            PLTTextField("Demandé par (facultatif)", text: $askedBy).textFieldStyle(.plt)
            PLTHints(text: $askedBy, known: items.reversed().map { $0.askedBy } + CTContactsView.store.load(defaultValue: []).map { $0.name })
            PLTTextField("Motif (facultatif)", text: $reason).textFieldStyle(.plt)
            PLTHints(text: $reason, known: items.reversed().map { $0.reason }, common: ["Malade", "Imprévu", "Congé"])
            Button(edited == nil ? "Ajouter le remplacement" : "Enregistrer") {
                if let old = edited {
                    save(old)
                    isAdding = false
                    return
                }
                add(EchReplacement(date: date, minutes: length, forWhom: forWhom, askedBy: askedBy, reason: reason))
                forWhom = ""
                reason = ""
                isAdding = false
            }
            .buttonStyle(.pltPrimary)
        }
    }

    @ViewBuilder
    private var history: some View {
        if !items.isEmpty {
            PLTListGroup {
                ForEach(items.sorted { $0.date > $1.date }) { item in
                    DOMenuRow(title: DonneesText.capitalized(DonneesText.nearDay(item.date, calendar: Calendar.current)), subtitle: detail(item),
                              value: Formatting.duration(minutes: item.minutes)) {
                        if modules.isActive("shift_swaps") && !item.forWhom.isEmpty {
                            Button("Noter dans le carnet d'échanges") { noteSwap(item) }
                        }
                        Button("Modifier") { edit(item) }
                        Button("Supprimer", role: .destructive) { remove(item) }
                    }
                }
            }
        }
    }

    private func detail(_ item: EchReplacement) -> String? {
        var parts: [String] = []
        if !item.forWhom.isEmpty { parts.append("Pour \(item.forWhom)") }
        if !item.askedBy.isEmpty { parts.append("Demandé par \(item.askedBy)") }
        if !item.reason.isEmpty { parts.append(item.reason) }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    /// Un remplacement devient « il ou elle me doit ce temps », une seule fois.
    private func noteSwap(_ item: EchReplacement) {
        var all: [EchSwap] = EchStores.swaps.load(defaultValue: [])
        if all.contains(where: { $0.id == item.id }) {
            note = "Déjà dans le carnet."
            return
        }
        note = "Noté dans le carnet."
        all.append(EchSwap(id: item.id, date: item.date, person: item.forWhom, direction: .took, status: .done, minutes: item.minutes))
        EchStores.swaps.save(all)
        undoCenter?.register(message: "Noté dans le carnet") {
            var current: [EchSwap] = EchStores.swaps.load(defaultValue: [])
            current.removeAll { $0.id == item.id }
            EchStores.swaps.save(current)
        }
    }

    private func edit(_ item: EchReplacement) {
        edited = item
        date = item.date
        length = item.minutes
        forWhom = item.forWhom
        askedBy = item.askedBy
        reason = item.reason
        isAdding = true
    }

    private func save(_ old: EchReplacement) {
        guard let index = items.firstIndex(where: { $0.id == old.id }) else { return }
        items[index].date = date
        items[index].minutes = length
        items[index].forWhom = forWhom
        items[index].askedBy = askedBy
        items[index].reason = reason
        EchStores.replacements.save(items)
    }

    private func add(_ item: EchReplacement) {
        items.append(item)
        EchStores.replacements.save(items)
        undoCenter?.register(message: "Remplacement ajouté") {
            items = EchStores.replacements.load(defaultValue: []).filter { $0.id != item.id }
            EchStores.replacements.save(items)
        }
    }

    private func remove(_ item: EchReplacement) {
        items.removeAll { $0.id == item.id }
        EchStores.replacements.save(items)
        undoCenter?.register(message: "Remplacement supprimé") {
            var all: [EchReplacement] = EchStores.replacements.load(defaultValue: [])
            all.append(item)
            EchStores.replacements.save(all)
            items = all
        }
    }
}
