import SwiftUI

struct EchReplacementView: View {
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.palette) private var palette
    @State private var items: [EchReplacement] = []
    @State private var date: Date = Date()
    @State private var hours: Double = 4
    @State private var forWhom: String = ""
    @State private var askedBy: String = ""
    @State private var reason: String = ""

    var body: some View {
        PLTScreen(title: "Remplacements") {
            FactsReader { facts in
                content(facts)
            }
        }
        .onAppear { items = EchStores.replacements.load(defaultValue: []) }
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        totals
        recent(facts)
        form
        history
    }

    private var totals: some View {
        let month: DateInterval = FactPeriods.month(Date(), calendar: Calendar.current)
        let total: Int = items.reduce(0) { $0 + $1.minutes }
        return PLTCard {
            Text(Formatting.duration(minutes: EchSwapRules.replacementMinutes(items, in: month)))
                .font(.largeTitle.weight(.bold).monospacedDigit())
            Text("de remplacement ce mois-ci, \(Formatting.duration(minutes: total)) au total.")
        }
    }

    @ViewBuilder
    private func recent(_ facts: AppFacts) -> some View {
        let marked: Set<UUID> = Set(items.compactMap { $0.sourceID })
        let since: Date = Date().addingTimeInterval(-14 * 86_400)
        let list: [SessionFact] = Array(facts.sessions.filter { (s: SessionFact) -> Bool in
            return s.activity == .work && s.start >= since && s.end != nil && !marked.contains(s.id)
        }.suffix(5).reversed())
        if !list.isEmpty {
            PLTSectionHeader(title: "C'était un remplacement ?")
            PLTListGroup {
                ForEach(list) { s in
                    PLTRow(symbol: "plus.circle", title: Formatting.dayTitle(s.start, calendar: Calendar.current),
                           subtitle: "Touche pour le compter",
                           value: Formatting.duration(minutes: minutes(s, facts: facts)),
                           action: { add(EchReplacement(date: s.start, minutes: minutes(s, facts: facts), sourceID: s.id)) })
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
            Stepper("Durée : \(Formatting.duration(minutes: Int(hours * 60)))", value: $hours, in: 0.5...16, step: 0.5)
            TextField("Pour qui (facultatif)", text: $forWhom).textFieldStyle(.roundedBorder)
            TextField("Demandé par (facultatif)", text: $askedBy).textFieldStyle(.roundedBorder)
            TextField("Motif (facultatif)", text: $reason).textFieldStyle(.roundedBorder)
            Button("Ajouter le remplacement") {
                add(EchReplacement(date: date, minutes: Int(hours * 60), forWhom: forWhom, askedBy: askedBy, reason: reason))
                forWhom = ""
                reason = ""
            }
            .buttonStyle(.pltPrimary)
        }
    }

    @ViewBuilder
    private var history: some View {
        ForEach(items.sorted { $0.date > $1.date }) { item in
            PLTCard {
                Text("\(Formatting.dayTitle(item.date, calendar: Calendar.current)) : \(Formatting.duration(minutes: item.minutes))")
                    .font(.headline)
                if !item.forWhom.isEmpty { Text("Pour \(item.forWhom)").font(.subheadline) }
                if !item.askedBy.isEmpty { Text("Demandé par \(item.askedBy)").font(.subheadline) }
                if !item.reason.isEmpty { Text(item.reason).font(.footnote).foregroundStyle(palette.textSecondary) }
                Button("Supprimer", role: .destructive) { remove(item) }.frame(minHeight: 44)
            }
        }
    }

    private func add(_ item: EchReplacement) {
        items.append(item)
        EchStores.replacements.save(items)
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
