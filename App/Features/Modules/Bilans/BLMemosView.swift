import SwiftUI

struct BLMemosView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var memos: [BLMemo] = []
    @State private var placeID: UUID? = nil
    @State private var text: String = ""
    @State private var once: Bool = false
    @State private var hasExpiry: Bool = false
    @State private var expiry: Date = Date()
    @State private var isAdding: Bool = false
    @State private var revealed: Set<UUID> = []
    @State private var addsPlace: Bool = false
    @State private var editedID: UUID? = nil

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
                    wall(facts)
                    form(facts)
                }
            }
        }
        .onAppear { memos = BLMemosView.store.load(defaultValue: []) }
        .sheet(isPresented: $addsPlace) { LieuAjoutView() }
    }

    @ViewBuilder
    private func wall(_ facts: AppFacts) -> some View {
        let here: UUID? = facts.running?.placeID
        let open: [BLMemo] = BilansMemos.open(memos, now: Date(), calendar: Calendar.current).filter { only == nil || $0.placeID == only }
        let sorted: [BLMemo] = open.filter { $0.placeID == here } + open.filter { $0.placeID != here }
        if sorted.isEmpty {
            MemoBlank()
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 260 : 150), spacing: Theme.Spacing.m, alignment: .top)], spacing: Theme.Spacing.l) {
                ForEach(sorted) { (memo: BLMemo) in note(memo, facts: facts, isHere: here != nil && memo.placeID == here) }
            }
            .padding(.vertical, Theme.Spacing.s)
        }
    }

    private func note(_ memo: BLMemo, facts: AppFacts, isHere: Bool) -> some View {
        let isShown: Bool = revealed.contains(memo.id)
        return MemoNote(memo: memo, place: facts.place(memo.placeID)?.name ?? "Lieu supprimé", isHere: isHere, isShown: isShown,
                        until: memo.expiry.map { "Jusqu'au \(DonneesText.dayTitle($0, calendar: Calendar.current).lowercased())" }) {
            if isShown { revealed.remove(memo.id) } else { revealed.insert(memo.id) }
        } done: {
            archive(memo)
        }
        .contextMenu {
            Button("Modifier", systemImage: "pencil") { edit(memo) }
            Button("Supprimer", systemImage: "trash", role: .destructive) { remove(memo) }
        }
        .accessibilityAction(named: "Modifier") { edit(memo) }
        .accessibilityAction(named: "Supprimer") { remove(memo) }
        .transition(.asymmetric(insertion: .offset(y: -30).combined(with: .opacity), removal: .offset(x: 40, y: 260).combined(with: .opacity)))
    }

    @ViewBuilder
    private func form(_ facts: AppFacts) -> some View {
        if facts.places.isEmpty {
            Button("Ajouter un lieu") { addsPlace = true }
                .buttonStyle(.pltPrimary)
        } else {
            let chosen: UUID? = chosenPlace(facts)
            CTAddForm(editedID == nil ? "Ajouter un mémo" : "Modifier le mémo", isOpen: $isAdding) {
                PLTPickerRow("Lieu", selection: Binding<UUID?>(get: { chosen }, set: { (id: UUID?) in placeID = id })) {
                    Text("Choisir").tag(UUID?.none)
                    ForEach(facts.places) { Text($0.name).tag(UUID?.some($0.id)) }
                }
                PLTTextField("Mémo", text: $text, axis: .vertical).textFieldStyle(.plt)
                if text.isEmpty { DOSuggestions(items: ["Badge", "Casier", "Se garer", "Entrée du personnel"]) { text = "\($0) : " } }
                Toggle("Une seule fois", isOn: $once).frame(minHeight: 44)
                Toggle("Avec une date de fin", isOn: $hasExpiry).frame(minHeight: 44)
                if hasExpiry { DatePicker("Jusqu'au", selection: $expiry, in: Date()..., displayedComponents: .date) }
                Button(editedID == nil ? "Ajouter" : "Enregistrer") { add(chosen) }
                    .buttonStyle(.pltPrimary)
                    .disabled(chosen == nil || text.trimmingCharacters(in: .whitespaces).isEmpty)
                CTNote(text: "Ne mets pas de mot de passe important ici.")
            }
            .onChange(of: isAdding) { (_: Bool, isOpen: Bool) in
                guard !isOpen, editedID != nil else { return }
                editedID = nil
                text = ""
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
        if let id = editedID {
            change { (all: inout [BLMemo]) in
                guard let index = all.firstIndex(where: { $0.id == id }) else { return }
                all[index].placeID = place
                all[index].text = text
                all[index].once = once
                all[index].expiry = hasExpiry ? expiry : nil
            }
            isAdding = false
            return
        }
        let memo: BLMemo = BLMemo(placeID: place, text: text, once: once, expiry: hasExpiry ? expiry : nil)
        // Il arrive ouvert : tu viens de l'écrire.
        revealed.insert(memo.id)
        change { $0.append(memo) }
        text = ""
        isAdding = false
    }

    private func edit(_ memo: BLMemo) {
        editedID = memo.id
        placeID = memo.placeID
        text = memo.text
        once = memo.once
        hasExpiry = memo.expiry != nil
        expiry = max(memo.expiry ?? Date(), Date())
        isAdding = true
    }

    private func change(_ edit: (inout [BLMemo]) -> Void) {
        withAnimation(.snappy) { edit(&memos) }
        BLMemosView.store.save(memos)
    }

    private func archive(_ memo: BLMemo) {
        change { (all: inout [BLMemo]) in
            for i in all.indices where all[i].id == memo.id { all[i].archived = true }
        }
        undoCenter?.register(message: "Mémo enlevé") {
            $memos.undo(in: BLMemosView.store) { (all: inout [BLMemo]) in
                for i in all.indices where all[i].id == memo.id { all[i].archived = false }
            }
        }
    }

    private func remove(_ memo: BLMemo) {
        guard let index = memos.firstIndex(where: { $0.id == memo.id }) else { return }
        change { $0.remove(at: index) }
        undoCenter?.register(message: "Mémo supprimé") { $memos.undo(in: BLMemosView.store) { $0.insert(memo, at: min(index, $0.count)) } }
    }
}
