import SwiftUI

struct CTJournalView: View {
    @State private var entries: [CTJournalEntry] = []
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
            PLTEmptyState(symbol: "book.closed", title: "Journal vide",
                          message: "Note ci-dessous un entretien, un avenant ou un échange important. Tes dates de contrat s'ajoutent toutes seules.")
        } else {
            ShareLink("Exporter en texte", item: ContratDocs.journalText(all, calendar: Calendar.current))
                .frame(minHeight: 44)
            ForEach(all) { e in
                PLTCard {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text(e.title).font(.headline)
                            CTNote(text: "\(Formatting.dayTitle(e.date, calendar: Calendar.current)) · \(e.kind)\(employerName(e.employerID, facts))")
                            if !e.note.isEmpty { Text(e.note).font(.subheadline) }
                        }
                        Spacer()
                        if ownIDs.contains(e.id) {
                            CTDeleteButton(what: "cette entrée") { remove(e.id) }
                        }
                    }
                }
            }
        }
    }

    private func employerName(_ id: UUID?, _ facts: AppFacts) -> String {
        guard let found = facts.employers.first(where: { $0.id == id }) else { return "" }
        return " · \(found.name)"
    }

    private func form(_ facts: AppFacts) -> some View {
        PLTCard {
            Text("Ajouter").font(.headline)
            TextField("Titre", text: $title).textFieldStyle(.roundedBorder)
            Picker("Type", selection: $kind) {
                ForEach(kinds, id: \.self) { Text($0).tag($0) }
            }
            DatePicker("Date", selection: $date, displayedComponents: .date)
            CTEmployerPicker(employers: facts.employers, selection: $employerID)
            TextField("Note", text: $note, axis: .vertical).textFieldStyle(.roundedBorder)
            Button("Ajouter au journal") { add() }
                .buttonStyle(.pltPrimary)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            CTNote(text: "Tout reste sur ton iPhone. Pas de pièces jointes pour l'instant.")
        }
    }

    private func add() {
        entries.append(CTJournalEntry(date: date, employerID: employerID, kind: kind, title: title, note: note))
        CTJournalView.store.save(entries)
        title = ""
        note = ""
    }

    private func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        CTJournalView.store.save(entries)
    }
}
