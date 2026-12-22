import SwiftUI

struct CTJournalView: View {
    @State private var entries: [CTJournalEntry] = []
    @State private var isAdding: Bool = false
    @State private var title: String = ""
    @State private var note: String = ""
    @State private var kind: String = "Échange"
    @State private var date: Date = Date()
    @State private var employerID: UUID? = nil

    static let store: JSONFileStore<[CTJournalEntry]> = JSONFileStore<[CTJournalEntry]>(fileName: "module_contract_journal.json")
    private let kinds: [String] = ["Entretien", "Signature", "Avenant", "Taux ou horaires", "Échange", "Formation", "Incident", "Note"]

    var body: some View {
        PLTScreen(title: "Journal de contrat") {
            FactsReader { facts in
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    timeline(facts)
                    form(facts)
                }
            }
        }
        .onAppear { entries = CTJournalView.store.load(defaultValue: []) }
    }

    @ViewBuilder
    private func timeline(_ facts: AppFacts) -> some View {
        let all: [CTJournalEntry] = (entries + ContratDocs.contractEntries(facts: facts)).sorted { $0.date > $1.date }
        let ownIDs: Set<UUID> = Set(entries.map { $0.id })
        if all.isEmpty {
            CTEmpty(symbol: "book.closed", title: "Journal vide")
        } else {
            PLTListGroup {
                ForEach(all) { e in
                    HStack(spacing: 0) {
                        PLTRow(title: e.title, subtitle: detail(e, facts), showsSeparator: e.id != all.last?.id)
                        if ownIDs.contains(e.id) {
                            CTDeleteButton(what: "cette entrée") { remove(e.id) }
                        }
                    }
                }
            }
            ShareLink("Exporter en texte", item: ContratDocs.journalText(all, calendar: Calendar.current))
                .buttonStyle(.pltText)
        }
    }

    private func detail(_ e: CTJournalEntry, _ facts: AppFacts) -> String {
        let day: String = PaieFormat.longDate(e.date, calendar: Calendar.current)
        let head: String = "\(day) · \(e.kind)\(employerName(e.employerID, facts))"
        return e.note.isEmpty ? head : "\(head)\n\(e.note)"
    }

    private func employerName(_ id: UUID?, _ facts: AppFacts) -> String {
        guard let found = facts.employers.first(where: { $0.id == id }) else { return "" }
        return " · \(found.name)"
    }

    private func form(_ facts: AppFacts) -> some View {
        CTAddForm("Ajouter au journal", isOpen: $isAdding) {
            PLTTextField("Titre", text: $title).textFieldStyle(.plt)
            PLTPickerRow("Type", selection: $kind) {
                ForEach(kinds, id: \.self) { Text($0).tag($0) }
            }
            DatePicker("Date", selection: $date, displayedComponents: .date).frame(minHeight: 44)
            CTEmployerPicker(employers: facts.employers, selection: $employerID)
            PLTTextField("Note", text: $note, axis: .vertical).textFieldStyle(.plt)
            Button("Enregistrer") { add() }
                .buttonStyle(.pltPrimary)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func add() {
        entries.append(CTJournalEntry(date: date, employerID: employerID, kind: kind, title: title, note: note))
        CTJournalView.store.save(entries)
        title = ""
        note = ""
        isAdding = false
    }

    private func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        CTJournalView.store.save(entries)
    }
}
