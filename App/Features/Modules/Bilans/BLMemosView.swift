import SwiftUI

struct BLMemosView: View {
    @State private var memos: [BLMemo] = []
    @State private var placeID: UUID? = nil
    @State private var text: String = ""
    @State private var once: Bool = false
    @State private var hasExpiry: Bool = false
    @State private var expiry: Date = Date()
    @State private var revealed: Set<UUID> = []

    static let store: JSONFileStore<[BLMemo]> = JSONFileStore<[BLMemo]>(fileName: "module_place_memos.json")

    var body: some View {
        PLTScreen(title: "Mémos de lieu") {
            FactsReader { facts in
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    list(facts)
                    form(facts)
                }
            }
        }
        .onAppear { memos = BLMemosView.store.load(defaultValue: []) }
    }

    @ViewBuilder
    private func list(_ facts: AppFacts) -> some View {
        let active: [BLMemo] = memos.filter { !$0.archived }
        let here: UUID? = facts.running?.placeID
        if active.isEmpty {
            PLTEmptyState(symbol: "note.text", title: "Aucun mémo", message: "Code du vestiaire, truc à ramener : attache-le à un lieu ci-dessous.")
        }
        ForEach(active.sorted { ($0.placeID == here ? 0 : 1) < ($1.placeID == here ? 0 : 1) }) { memo in
            PLTCard {
                if memo.placeID == here { PLTChip("Tu y es", kind: .work) }
                HStack {
                    Text(facts.place(memo.placeID)?.name ?? "Lieu supprimé").font(.headline)
                    Spacer()
                    CTDeleteButton(what: "ce mémo") { remove(memo.id) }
                }
                if revealed.contains(memo.id) {
                    Text(memo.text)
                    if memo.once {
                        Button("Vu, archive-le") { archive(memo.id) }.frame(minHeight: 44)
                    }
                } else {
                    Button("Afficher") { revealed.insert(memo.id) }.frame(minHeight: 44)
                }
            }
        }
    }

    @ViewBuilder
    private func form(_ facts: AppFacts) -> some View {
        if facts.places.isEmpty {
            CTNote(text: "Ajoute d'abord un lieu dans l'onglet Lieux.")
        } else {
            PLTCard {
                Picker("Lieu", selection: $placeID) {
                    Text("Choisir").tag(UUID?.none)
                    ForEach(facts.places) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                TextField("Mémo", text: $text, axis: .vertical).textFieldStyle(.roundedBorder)
                Toggle("Une seule fois", isOn: $once)
                Toggle("Avec une date de fin", isOn: $hasExpiry)
                if hasExpiry { DatePicker("Jusqu'au", selection: $expiry, displayedComponents: .date) }
                Button("Ajouter") { add() }
                    .buttonStyle(.pltPrimary)
                    .disabled(placeID == nil || text.isEmpty)
                CTNote(text: "Ne mets pas de mot de passe important ici.")
            }
        }
    }

    private func add() {
        guard let place = placeID else { return }
        memos.append(BLMemo(placeID: place, text: text, once: once, expiry: hasExpiry ? expiry : nil))
        BLMemosView.store.save(memos)
        text = ""
    }

    private func archive(_ id: UUID) {
        guard let i = memos.firstIndex(where: { $0.id == id }) else { return }
        memos[i].archived = true
        BLMemosView.store.save(memos)
    }

    private func remove(_ id: UUID) {
        memos.removeAll { $0.id == id }
        BLMemosView.store.save(memos)
    }
}
