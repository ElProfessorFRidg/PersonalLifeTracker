import SwiftUI

struct CTJournalView: View {
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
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
        FactsReader { (facts: AppFacts) in page(facts) }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { entries = CTJournalView.store.load(defaultValue: []) }
    }

    private func page(_ facts: AppFacts) -> some View {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let all: [CTJournalEntry] = (entries + ContratDocs.contractEntries(facts: facts) + ContratDocs.milestones(facts: facts, now: now, calendar: calendar))
            .sorted { $0.date != $1.date ? $0.date > $1.date : $0.id.uuidString < $1.id.uuidString }
        return PLTHeroScreen(title: "Journal du contrat") {
            hero(ContratDocs.span(facts: facts, now: now, calendar: calendar))
        } content: {
            form(facts)
            if !all.isEmpty {
                PLTCard { timeline(all, facts: facts, now: now) }
                ShareLink("Exporter en texte", item: ContratDocs.journalText(all, calendar: calendar))
                    .buttonStyle(.pltText)
            }
        }
    }

    @ViewBuilder
    private func hero(_ span: CTStanding?) -> some View {
        if let span = span {
            let unit: String = span.days > 1 ? "jours" : "jour"
            if let share = span.share {
                PLTArcGauge(done: share, target: 1, tone: .work, summary: "\(span.days) \(unit) \(span.caption)") {
                    VStack(spacing: Theme.Spacing.xs) {
                        PLTHeroFigure("\(span.days)", suffix: unit)
                        PLTHeroCaption(span.caption)
                    }
                }
            } else {
                PLTHeroFigure("\(span.days)", suffix: unit)
                PLTHeroCaption(span.caption)
            }
        } else {
            ToolHeadline("Aucun contrat en cours")
        }
    }

    // MARK: - La frise

    /// Le plus récent en haut. Ce qui vient est en pointillés, au-dessus d'aujourd'hui.
    private func timeline(_ all: [CTJournalEntry], facts: AppFacts, now: Date) -> some View {
        let ownIDs: Set<UUID> = Set(entries.map { $0.id })
        let coming: [CTJournalEntry] = all.filter { $0.date > now }
        let past: [CTJournalEntry] = all.filter { $0.date <= now }
        return VStack(spacing: 0) {
            ForEach(coming) { (e: CTJournalEntry) in line(e, facts: facts, isComing: true, isOwn: ownIDs.contains(e.id), isLast: false) }
            CTRail(style: .today, isLast: past.isEmpty) {
                Text("Aujourd'hui").font(.subheadline.weight(.semibold)).foregroundStyle(palette.work)
            }
            ForEach(past) { (e: CTJournalEntry) in line(e, facts: facts, isComing: false, isOwn: ownIDs.contains(e.id), isLast: e.id == past.last?.id) }
        }
    }

    @ViewBuilder
    private func line(_ e: CTJournalEntry, facts: AppFacts, isComing: Bool, isOwn: Bool, isLast: Bool) -> some View {
        let style: CTRailStyle = isComing ? .coming : (isOwn ? .own : .past)
        let row = CTRail(style: style, isLast: isLast) {
            VStack(alignment: .leading, spacing: 2) {
                Text(e.title).font(.body.weight(.medium)).foregroundStyle(palette.textPrimary)
                Text(detail(e, facts)).font(.footnote).foregroundStyle(palette.textSecondary)
                // Un long message tient en trois lignes : le toucher l'ouvre en entier.
                if !e.note.isEmpty { Text(isOwn ? CTJournalView.short(e.note) : e.note).font(.footnote).foregroundStyle(palette.textSecondary).lineLimit(isOwn ? 3 : nil) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        if isOwn {
            Button { edit(e) } label: { row }
                .buttonStyle(.plain)
                .contextMenu { Button("Supprimer", role: .destructive) { remove(e) } }
                .pltSwipeActions([PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { remove(e) }])
        } else {
            row
        }
    }

    private func detail(_ e: CTJournalEntry, _ facts: AppFacts) -> String {
        let day: String = PaieFormat.longDate(e.date, calendar: Calendar.current)
        // « Début : Magasin » dit déjà le contrat et l'employeur.
        let employer: String = employerName(e.employerID, facts)
        return [day, e.kind == "Contrat" ? "" : e.kind, e.title.contains(employer) ? "" : employer].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Les retours à la ligne d'un message prendraient toute la place.
    private static func short(_ note: String) -> String {
        return note.split(whereSeparator: { $0.isNewline }).joined(separator: " ")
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

    private func remove(_ entry: CTJournalEntry) {
        if editedID == entry.id {
            clear()
            isAdding = false
        }
        withAnimation(.snappy) { entries.removeAll { $0.id == entry.id } }
        CTJournalView.store.save(entries)
        undoCenter?.register(message: "Entrée supprimée") {
            withAnimation(.snappy) { entries.append(entry) }
            CTJournalView.store.save(entries)
        }
    }
}

private enum CTRailStyle { case coming, today, own, past }

/// Une ligne de frise : son point, le trait jusqu'à la suivante, et son texte.
private struct CTRail<Content: View>: View {
    @Environment(\.palette) private var palette
    let style: CTRailStyle
    let isLast: Bool
    let content: Content

    init(style: CTRailStyle, isLast: Bool, @ViewBuilder content: () -> Content) {
        self.style = style
        self.isLast = isLast
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            dot.frame(width: 22, height: 22)
            content
                .padding(.bottom, isLast ? 0 : Theme.Spacing.l)
                .frame(maxWidth: .infinity, minHeight: 22, alignment: .topLeading)
        }
        // Le trait passe derrière, du bas de ce point au haut du suivant.
        .background(alignment: .topLeading) {
            if !isLast {
                CTRailLine()
                    .stroke(style == .coming ? palette.textTertiary : palette.work.opacity(0.5),
                            style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: style == .coming ? [1, 8] : []))
                    .frame(width: 22)
                    .padding(.top, 28)
                    .padding(.bottom, 6)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var dot: some View {
        switch style {
        case .coming: Circle().strokeBorder(palette.textTertiary, lineWidth: 3).padding(3)
        case .today: Circle().fill(palette.work).overlay { Circle().fill(palette.surface).padding(7) }
        case .own: Circle().fill(palette.work).overlay { Image(systemName: "pencil").font(.system(size: 11, weight: .heavy)).foregroundStyle(palette.background) }
        case .past: Circle().fill(palette.work).padding(4)
        }
    }
}

private struct CTRailLine: Shape {
    func path(in rect: CGRect) -> Path {
        return Path { (path: inout Path) in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        }
    }
}
