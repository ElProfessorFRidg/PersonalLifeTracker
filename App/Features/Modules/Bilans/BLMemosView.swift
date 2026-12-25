import SwiftUI

struct BLMemosView: View {
    @State private var memos: [BLMemo] = []
    @State private var placeID: UUID? = nil
    @State private var text: String = ""
    @State private var once: Bool = false
    @State private var hasExpiry: Bool = false
    @State private var expiry: Date = Date()
    @State private var isAdding: Bool = false
    @State private var revealed: Set<UUID> = []
    @State private var addsPlace: Bool = false

    /// Ouvert depuis un lieu : ses mémos seulement.
    private let only: UUID?

    init(place: UUID? = nil) {
        only = place
        _placeID = State(initialValue: place)
    }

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
        .sheet(isPresented: $addsPlace) { LieuAjoutView() }
    }

    @ViewBuilder
    private func list(_ facts: AppFacts) -> some View {
        let active: [BLMemo] = memos.filter { !$0.archived && (only == nil || $0.placeID == only) }
        let here: UUID? = facts.running?.placeID
        let sorted: [BLMemo] = active.sorted { ($0.placeID == here ? 0 : 1) < ($1.placeID == here ? 0 : 1) }
        if active.isEmpty {
            CTEmpty(symbol: ModuleIcons.symbol(for: "place_memos"), title: "Aucun mémo")
        } else {
            PLTListGroup {
                ForEach(sorted) { memo in
                    row(memo, facts: facts, isHere: memo.placeID == here, isLast: memo.id == sorted.last?.id)
                }
            }
        }
    }

    /// Le texte reste caché tant qu'on ne touche pas la ligne.
    private func row(_ memo: BLMemo, facts: AppFacts, isHere: Bool, isLast: Bool) -> some View {
        let isShown: Bool = revealed.contains(memo.id)
        let name: String = facts.place(memo.placeID)?.name ?? "Lieu supprimé"
        return HStack(spacing: 0) {
            PLTRow(title: isHere ? "\(name), tu y es" : name, subtitle: isShown ? memo.text : "••••••",
                   value: isShown ? "Masquer" : "Afficher", showsSeparator: !isLast) {
                if isShown { revealed.remove(memo.id) } else { revealed.insert(memo.id) }
            }
            .accessibilityLabel(isShown ? "\(name), \(memo.text), masquer" : "\(name), mémo caché, afficher")
            if isShown && memo.once {
                Button { archive(memo.id) } label: {
                    Image(systemName: "checkmark").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Vu, archiver ce mémo")
            }
            CTDeleteButton(what: "ce mémo") { remove(memo.id) }
        }
    }

    @ViewBuilder
    private func form(_ facts: AppFacts) -> some View {
        if facts.places.isEmpty {
            Button("Ajouter un lieu") { addsPlace = true }
                .buttonStyle(.pltPrimary)
        } else {
            let chosen: UUID? = chosenPlace(facts)
            CTAddForm("Ajouter un mémo", isOpen: $isAdding) {
                PLTPickerRow("Lieu", selection: Binding<UUID?>(get: { chosen }, set: { (id: UUID?) in placeID = id })) {
                    Text("Choisir").tag(UUID?.none)
                    ForEach(facts.places) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                PLTTextField("Mémo", text: $text, axis: .vertical).textFieldStyle(.plt)
                if text.isEmpty { DOSuggestions(items: ["Badge", "Casier", "Se garer", "Entrée du personnel"]) { text = "\($0) : " } }
                Toggle("Une seule fois", isOn: $once).frame(minHeight: 44)
                Toggle("Avec une date de fin", isOn: $hasExpiry).frame(minHeight: 44)
                if hasExpiry { DatePicker("Jusqu'au", selection: $expiry, in: Date()..., displayedComponents: .date) }
                Button("Ajouter") { add(chosen) }
                    .buttonStyle(.pltPrimary)
                    .disabled(chosen == nil || text.trimmingCharacters(in: .whitespaces).isEmpty)
                CTNote(text: "Ne mets pas de mot de passe important ici.")
            }
        }
    }

    /// Le lieu choisi, sinon celui où tu es, sinon le seul qui existe.
    private func chosenPlace(_ facts: AppFacts) -> UUID? {
        if let id = placeID, facts.place(id) != nil { return id }
        if let here = facts.running?.placeID { return here }
        return facts.places.count == 1 ? facts.places.first?.id : nil
    }

    private func add(_ chosen: UUID?) {
        guard let place = chosen else { return }
        memos.append(BLMemo(placeID: place, text: text, once: once, expiry: hasExpiry ? expiry : nil))
        BLMemosView.store.save(memos)
        text = ""
        isAdding = false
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
