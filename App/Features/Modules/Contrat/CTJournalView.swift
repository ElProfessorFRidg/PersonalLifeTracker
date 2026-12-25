import SwiftUI

struct CTJournalView: View {
    @State private var entries: [CTJournalEntry] = []
    @State private var isAdding: Bool = false
    @State private var title: String = ""
    @State private var note: String = ""
    @State private var kind: String = "Échange"
    @State private var date: Date = Date()
    @State private var employerID: UUID? = nil
    @State private var editedID: UUID? = nil

    static let store: JSONFileStore<[CTJournalEntry]> = JSONFileStore<[CTJournalEntry]>(fileName: "module_contract_journal.json")
    private let kinds: [String] = ["Entretien", "Signature", "Avenant", "Taux ou horaires", "Échange", "Formation", "Incident", "Note"]

    var body: some View {
        PLTScreen(title: "Journal du contrat") {
            FactsReader { facts in
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    timeline(facts)
                    form(facts)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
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
                        PLTRow(title: e.title, subtitle: detail(e, facts), showsSeparator: e.id != all.last?.id,
                               action: ownIDs.contains(e.id) ? { edit(e) } : nil)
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
        // « Début : Magasin » dit déjà le contrat et l'employeur.
        let employer: String = employerName(e.employerID, facts)
        let head: String = [day, e.kind == "Contrat" ? "" : e.kind, e.title.contains(employer) ? "" : employer].filter { !$0.isEmpty }.joined(separator: " · ")
        return e.note.isEmpty ? head : "\(head)\n\(e.note)"
    }

    private func employerName(_ id: UUID?, _ facts: AppFacts) -> String {
        return facts.employers.first(where: { $0.id == id })?.name ?? ""
    }

    private func form(_ facts: AppFacts) -> some View {
        CTAddForm(editedID == nil ? "Ajouter au journal" : "Modifier l'entrée", isOpen: formOpen(facts)) {
            PLTTextField("Titre", text: $title).textFieldStyle(.plt)
            PLTPickerRow("Type", selection: $kind) {
                ForEach(kinds, id: \.self) { Text($0).tag($0) }
            }
            DatePicker("Date", selection: $date, displayedComponents: .date).frame(minHeight: 44)
            if !facts.employers.isEmpty {
                CTEmployerPicker(employers: facts.employers, selection: $employerID)
            }
            PLTTextField("Note", text: $note, axis: .vertical).textFieldStyle(.plt)
            Button("Enregistrer") { add() }
                .buttonStyle(.pltPrimary)
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func formOpen(_ facts: AppFacts) -> Binding<Bool> {
        return Binding<Bool>(get: { isAdding }, set: { (open: Bool) in
            if open {
                date = Date()
                employerID = facts.employers.count == 1 ? facts.employers.first?.id : nil
            } else {
                clear()
            }
            isAdding = open
        })
    }

    private func clear() {
        editedID = nil
        title = ""
        note = ""
        kind = "Échange"
    }

    private func edit(_ e: CTJournalEntry) {
        editedID = e.id
        title = e.title
        note = e.note
        kind = e.kind
        date = e.date
        employerID = e.employerID
        isAdding = true
    }

    private func add() {
        var entry: CTJournalEntry = CTJournalEntry(date: date, employerID: employerID, kind: kind, title: title, note: note)
        if let id = editedID, let index = entries.firstIndex(where: { $0.id == id }) {
            entry.id = id
            entries[index] = entry
        } else {
            entries.append(entry)
        }
        CTJournalView.store.save(entries)
        clear()
        isAdding = false
    }

    private func remove(_ id: UUID) {
        if editedID == id {
            clear()
            isAdding = false
        }
        entries.removeAll { $0.id == id }
        CTJournalView.store.save(entries)
    }
}
