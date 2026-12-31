import SwiftUI

/// Module till_codes : un seul champ cherche et ajoute. Le code sort en gros, comme sur l'écran de la caisse.
struct TillCodesView: View {
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?

    @State private var data: TillCodesData = TillCodesData.load()
    @State private var text: String = ""
    @State private var chosen: String? = nil
    @State private var edited: TillCode? = nil
    @State private var isReading: Bool = false
    @State private var hasFailed: Bool = false
    @State private var showsAll: Bool = false
    @FocusState private var isTyping: Bool

    private static let shortList: Int = 30

    var body: some View {
        let reading: TillCodes.Reading = TillCodes.read(text)
        // Un ajout qui s'écrit ne filtre plus la liste.
        let found: [TillCode] = TillCodes.found(reading.codes.isEmpty ? text : "", in: data.codes)
        PLTHeroScreen(title: "Codes de caisse", tone: .work) {
            hero(found, isSearching: reading.codes.isEmpty && !text.isEmpty)
        } content: {
            entry(reading)
            list(found)
        } bar: {
            if data.codes.count >= 2 && text.isEmpty {
                NavigationLink {
                    TillQuizView(codes: data.codes) { (id: String, isRight: Bool) in data = TillCodes.answered(id, isRight: isRight, in: data) }
                } label: { Text("T'entraîner") }
                    .buttonStyle(.pltPrimary)
            }
        }
        .onChange(of: data) { (_: TillCodesData, value: TillCodesData) in value.save() }
        .sheet(item: $edited) { (code: TillCode) in
            TillCodeSheet(code: code) { (next: TillCode) in
                guard let index = data.codes.firstIndex(where: { $0.id == next.id }) else { return }
                withAnimation(.snappy) { data.codes[index] = next }
            }
        }
        .sensoryFeedback(.success, trigger: data.codes.count) { (old: Int, new: Int) in new > old }
        .sensoryFeedback(.selection, trigger: chosen)
    }

    // MARK: L'écran de la caisse

    @ViewBuilder
    private func hero(_ found: [TillCode], isSearching: Bool) -> some View {
        if data.codes.isEmpty {
            ToolHeadline("Quel code t'oublies tout le temps ?")
        } else {
            let code: TillCode? = isSearching ? found.first : data.codes.first { $0.id == chosen }
            let left: Int = TillCodes.unknown(data.codes).count
            TillDisplay(title: code?.name ?? TillCodes.count(data.codes.count), digits: code?.code ?? "", note: code == nil && left > 0 ? "\(left) à apprendre" : nil)
                .overlay(alignment: .topTrailing) {
                    if let code = code {
                        Menu {
                            Button { edited = code } label: { Label("Modifier", systemImage: "pencil") }
                            Button(role: .destructive) { remove(code) } label: { Label("Supprimer", systemImage: "trash") }
                        } label: {
                            Image(systemName: "ellipsis").font(.headline).foregroundStyle(TillDisplay.light).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.pltTap)
                        .accessibilityLabel("Options, \(code.name)")
                    }
                }
                .pltAnimation(.snappy(duration: 0.3), value: code)
        }
    }

    // MARK: Chercher, ajouter

    private func entry(_ reading: TillCodes.Reading) -> some View {
        PLTCard {
            PLTTextField("Banane 4011", text: $text, axis: .vertical)
                .lineLimit(1...8)
                .textFieldStyle(.plt)
                .focused($isTyping)
                .accessibilityLabel("Chercher ou ajouter un code")
            if !reading.codes.isEmpty {
                Button(addTitle(reading.codes)) { add(reading) }
                    .buttonStyle(.pltPrimary)
            } else if text.isEmpty {
                CodePhotoButton(isBusy: isReading) { (images: [UIImage]) in read(images) }
                if hasFailed { Text("Aucun code lu.").font(.subheadline).foregroundStyle(palette.textSecondary) }
            }
        }
    }

    private func addTitle(_ codes: [TillCode]) -> String {
        guard codes.count == 1, let one = codes.first else { return "Ajouter les \(codes.count) codes" }
        let isKnown: Bool = data.codes.contains { TillCodes.key($0.name) == TillCodes.key(one.name) }
        return isKnown ? "\(one.name) passe à \(one.code)" : "Ajouter \(one.name), \(one.code)"
    }

    private func add(_ reading: TillCodes.Reading) {
        let before: TillCodesData = data
        withAnimation(.snappy) { data = TillCodes.added(reading.codes, to: data) }
        // Ce qui n'a pas été lu reste, à compléter.
        text = reading.left.joined(separator: "\n")
        if text.isEmpty { isTyping = false }
        if let last = reading.codes.last { chosen = data.codes.first { TillCodes.key($0.name) == TillCodes.key(last.name) }?.id }
        if data == before { return }
        let after: TillCodesData = data
        undoCenter?.register(message: reading.codes.count == 1 ? "Code noté" : "\(reading.codes.count) codes notés") {
            $data.undo { (all: inout TillCodesData) in
                for one in after.codes where !before.codes.contains(one) {
                    all.codes.removeAll { $0.id == one.id }
                    if let old = before.codes.first(where: { $0.id == one.id }) { all.codes.append(old) }
                }
            }
        }
    }

    /// La feuille en photo remplit le champ : tu relis avant d'ajouter.
    private func read(_ images: [UIImage]) {
        isReading = true
        hasFailed = false
        Task { @MainActor in
            var codes: [TillCode] = []
            for image in images {
                guard let page = ScheduleOCR.normalizedImage(image), let lines = try? await ScheduleOCR.recognizeLines(in: page) else { continue }
                codes += TillCodes.read(photo: lines)
            }
            hasFailed = codes.isEmpty
            text = codes.map { "\($0.name) \($0.code)" }.joined(separator: "\n")
            isReading = false
        }
    }

    // MARK: La liste

    @ViewBuilder
    private func list(_ found: [TillCode]) -> some View {
        if found.isEmpty && !data.codes.isEmpty {
            Text("Pas encore noté.").font(.body).foregroundStyle(palette.textSecondary)
        } else if !found.isEmpty {
            let visible: [TillCode] = showsAll ? found : Array(found.prefix(TillCodesView.shortList))
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Tes codes")
                PLTListGroup {
                    ForEach(visible) { (code: TillCode) in
                        PLTRow(title: code.name, subtitle: TillCodes.isKnown(code) ? "Su" : nil, value: code.code, showsSeparator: code.id != visible.last?.id) {
                            withAnimation(.snappy) { chosen = code.id }
                            if !text.isEmpty { text = "" }
                            isTyping = false
                        }
                        .contextMenu {
                            Button { edited = code } label: { Label("Modifier", systemImage: "pencil") }
                            Button(role: .destructive) { remove(code) } label: { Label("Supprimer", systemImage: "trash") }
                        }
                    }
                }
                if found.count > visible.count {
                    Button("Voir les \(found.count)") { withAnimation(.snappy) { showsAll = true } }
                        .buttonStyle(.pltSecondary)
                }
            }
        }
    }

    private func remove(_ code: TillCode) {
        guard let index = data.codes.firstIndex(where: { $0.id == code.id }) else { return }
        withAnimation(.snappy) { _ = data.codes.remove(at: index) }
        undoCenter?.register(message: "Code \(code.name) supprimé") { $data.undo { $0.codes.insert(code, at: min(index, $0.codes.count)) } }
    }
}

/// L'afficheur : le produit au-dessus, ses chiffres en vert.
struct TillDisplay: View {
    static let light: Color = Color(hex: 0x8CF7B4)
    private static let glass: Color = Color(hex: 0x10241A)
    private static let wrong: Color = Color(hex: 0xFFB199)

    let title: String
    let digits: String
    var note: String? = nil
    var isWrong: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title)
                .font(.title3.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .padding(.trailing, 44)
            ZStack(alignment: .trailing) {
                // Les segments éteints.
                Text(String(repeating: "8", count: max(4, digits.count))).opacity(0.1).accessibilityHidden(true)
                Text(digits).contentTransition(.numericText())
            }
            .font(.system(size: 60, weight: .bold, design: .monospaced))
            .lineLimit(1)
            .minimumScaleFactor(0.3)
            .frame(maxWidth: .infinity, alignment: .trailing)
            Text(note ?? " ").font(.subheadline.weight(.medium)).opacity(0.85)
        }
        .foregroundStyle(isWrong ? TillDisplay.wrong : TillDisplay.light)
        .padding(Theme.Spacing.m)
        .background(TillDisplay.glass, in: RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, digits, note ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

private struct TillCodeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TillCode
    let save: (TillCode) -> Void

    init(code: TillCode, save: @escaping (TillCode) -> Void) {
        _draft = State(initialValue: code)
        self.save = save
    }

    private var isFull: Bool { return ![draft.name, draft.code].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }

    var body: some View {
        NavigationStack {
            PLTScreen(title: "Code") {
                PLTCard {
                    PLTTextField("Produit", text: $draft.name).textFieldStyle(.plt).accessibilityLabel("Produit")
                    PLTTextField("Code", text: $draft.code).textFieldStyle(.plt).keyboardType(.numberPad).accessibilityLabel("Code")
                }
                Button("Enregistrer") {
                    draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    draft.code = draft.code.filter { $0.isASCII && $0.isNumber }
                    save(draft)
                    dismiss()
                }
                .buttonStyle(.pltPrimary)
                .disabled(!isFull || !draft.code.contains { $0.isASCII && $0.isNumber })
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
