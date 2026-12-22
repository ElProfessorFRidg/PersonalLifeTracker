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
        return StatTile(label: "Temps annexes ce mois-ci", value: Formatting.duration(minutes: s.total),
                        note: "Payé \(Formatting.duration(minutes: s.paid)), non payé \(Formatting.duration(minutes: s.unpaid)), à renseigner \(Formatting.duration(minutes: s.unknown))",
                        tone: .work)
    }

    private func addCard(_ facts: AppFacts) -> some View {
        let last: SessionFact? = ContratWork.workSessions(facts).last
        return PLTCard {
            Picker("Type", selection: $label) {
                ForEach(labels, id: \.self) { Text($0).tag($0) }
            }
            Stepper("\(minutes) min", value: $minutes, in: 5...480, step: 5)
            Button("Ajouter") { add(last) }.buttonStyle(.pltPrimary)
            if let s = last {
                CTNote(text: "Rattaché à ta session du \(Formatting.dayTitle(s.start, calendar: Calendar.current)). Ses horaires ne changent pas.")
            } else {
                CTNote(text: "Pas encore de session de taf : ce temps sera daté d'aujourd'hui.")
            }
        }
    }

    private var list: some View {
        ForEach(entries.sorted { $0.date > $1.date }.prefix(30)) { e in
            PLTCard {
                HStack {
                    VStack(alignment: .leading) {
                        Text("\(e.label), \(Formatting.duration(minutes: e.minutes))").font(.headline)
                        CTNote(text: Formatting.dayTitle(e.date, calendar: Calendar.current))
                    }
                    Spacer()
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
                Toggle("Compte dans le quota", isOn: quota(e.id))
            }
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

    private func quota(_ id: UUID) -> Binding<Bool> {
        return Binding<Bool>(get: { entries.first(where: { $0.id == id })?.inQuota ?? false }, set: { value in
            guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
            entries[i].inQuota = value
            CTExtraTimeView.store.save(entries)
        })
    }
}
