import SwiftUI

struct CTExtraTimeView: View {
    @State private var entries: [CTExtraEntry] = []
    @State private var label: String = "Briefing"
    @State private var minutes: Int = 10

    private static let store: JSONFileStore<[CTExtraEntry]> = JSONFileStore<[CTExtraEntry]>(fileName: "module_extra_time.json")
    private let labels: [String] = ["Briefing", "Habillage", "Formation", "Rangement", "Attente"]

    var body: some View {
        PLTScreen(title: "Temps annexes") {
            FactsReader { facts in
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    summary
                    addCard(facts)
                    list
                }
            }
        }
        .onAppear { entries = CTExtraTimeView.store.load(defaultValue: []) }
    }

    private var summary: some View {
        let s: CTExtraSummary = CTExtraSummary.of(entries, in: FactPeriods.month(Date(), calendar: Calendar.current))
        var parts: [String] = []
        if s.paid > 0 { parts.append("Payé \(Formatting.duration(minutes: s.paid))") }
        if s.unpaid > 0 { parts.append("Non payé \(Formatting.duration(minutes: s.unpaid))") }
        if s.unknown > 0 { parts.append("À renseigner \(Formatting.duration(minutes: s.unknown))") }
        return StatTile(label: "Temps annexes ce mois-ci", value: Formatting.duration(minutes: s.total),
                        note: parts.isEmpty ? nil : parts.joined(separator: ", "), tone: .work)
    }

    private func addCard(_ facts: AppFacts) -> some View {
        let last: SessionFact? = ContratWork.workSessions(facts).last
        let day: String = Formatting.dayTitle(last?.start ?? Date(), calendar: Calendar.current)
        return PLTCard {
            PLTPickerRow("Type", selection: $label) {
                ForEach(labels, id: \.self) { Text($0).tag($0) }
            }
            PLTStepperRow("Durée", valueText: Formatting.duration(minutes: minutes), value: $minutes, in: 5...480, step: 5)
            Button("Ajouter au \(day)") { add(last) }.buttonStyle(.pltPrimary)
        }
    }

    private var shown: [CTExtraEntry] {
        return Array(entries.sorted { $0.date > $1.date }.prefix(30))
    }

    @ViewBuilder
    private var list: some View {
        if !shown.isEmpty {
            PLTListGroup {
                ForEach(shown) { e in
                    entryRow(e)
                }
            }
        }
    }

    private func entryRow(_ e: CTExtraEntry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                PLTRow(title: e.label, subtitle: Formatting.dayTitle(e.date, calendar: Calendar.current),
                       value: Formatting.duration(minutes: e.minutes), showsSeparator: false)
                CTDeleteButton(what: "ce temps") {
                    entries.removeAll { $0.id == e.id }
                    CTExtraTimeView.store.save(entries)
                }
            }
            Picker("Payé ?", selection: paid(e.id)) {
                Text("Payé").tag("yes")
                Text("Non payé").tag("no")
                Text("À renseigner").tag("unknown")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.bottom, Theme.Spacing.s)
            if e.id != shown.last?.id { Divider() }
        }
    }

    private func add(_ session: SessionFact?) {
        entries.append(CTExtraEntry(sessionID: session?.id, date: session?.start ?? Date(), label: label, minutes: minutes))
        CTExtraTimeView.store.save(entries)
    }

    private func paid(_ id: UUID) -> Binding<String> {
        return Binding<String>(get: { entries.first(where: { $0.id == id })?.paid ?? "unknown" }, set: { value in
            guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
            entries[i].paid = value
            CTExtraTimeView.store.save(entries)
        })
    }
}
