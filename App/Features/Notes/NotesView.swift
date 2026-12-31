import SwiftUI
import SwiftData

/// Cible d'une feuille d'édition : une note existante ou une nouvelle note.
struct NoteEditTarget: Identifiable {
    let id: UUID
    let noteID: UUID?
    let day: Date
    let sessionUID: UUID?
}

/// Écran `notes` (section 39) : notes de journée par jour, recherche par texte ou tag, modification et suppression annulables.
/// Poussé dans une NavigationStack existante.
struct NotesView: View {
    private let store: DayNoteStore = DayNoteStore.shared

    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var query: String = ""
    @State private var target: NoteEditTarget? = nil

    private var calendar: Calendar { return Calendar.current }

    var body: some View {
        FactsReader { (facts: AppFacts) in page(facts) }
    }

    private func page(_ facts: AppFacts) -> some View {
        let written: [DayNote] = DayNotesRules.fromSessions(facts.sessions, calendar: calendar)
        let all: [DayNote] = store.notes + written
        let found: [DayNote] = DayNotesRules.search(all, query: query)
        let groups: [DayNoteGroup] = DayNotesRules.groupedByDay(found, calendar: calendar)
        return PLTScreen(title: "Notes de journée") {
            if all.isEmpty {
                PLTEmptyState(symbol: "note.text", title: "Pas encore de note",
                              actionTitle: "Ajouter une note", action: { addNote() })
            } else {
                DOAddButton(title: "Ajouter une note") { addNote() }
                PLTTextField("Chercher dans tes notes", text: $query)
                    .textFieldStyle(.plt)
                    .accessibilityLabel("Chercher dans tes notes")
            }

            if all.isEmpty {
                PLTStarterList(title: "Tes dernières journées", items: Starters.notes(facts: facts, now: Date(), calendar: calendar)) { (item: Starter) in
                    target = NoteEditTarget(id: UUID(), noteID: nil, day: item.start, sessionUID: item.sourceID)
                }
            } else if groups.isEmpty {
                DOMention(text: "Aucune note ne contient « \(query) ».")
            } else {
                ForEach(groups, id: \.day) { (group: DayNoteGroup) in
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        PLTSectionHeader(title: DonneesText.capitalized(DonneesText.nearDay(group.day, calendar: calendar)))
                        PLTListGroup {
                            ForEach(Array(group.notes.enumerated()), id: \.element.id) { item in
                                row(item.element, isLast: item.offset == group.notes.count - 1, facts: facts)
                            }
                        }
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(item: $target) { (t: NoteEditTarget) in
            NoteEditSheet(target: t)
        }
    }

    @ViewBuilder
    private func row(_ note: DayNote, isLast: Bool, facts: AppFacts) -> some View {
        if note.id == note.sessionUID {
            // Écrite sur une session : elle se change là-bas.
            NavigationLink { SessionByID(id: note.id) } label: {
                PLTRow(title: note.text, subtitle: sessionTitle(note.id, facts: facts), showsChevron: true, showsSeparator: !isLast)
            }
            .buttonStyle(.pltRow)
        } else {
            PLTRow(title: note.text, subtitle: subtitle(note), showsChevron: true, showsSeparator: !isLast,
                   action: { target = NoteEditTarget(id: note.id, noteID: note.id, day: note.day, sessionUID: note.sessionUID) })
                .pltSwipeActions([PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { delete(note) }])
        }
    }

    private func sessionTitle(_ id: UUID, facts: AppFacts) -> String? {
        return facts.sessions.first { $0.id == id }.map { "\($0.placeName ?? $0.activity.title), \(Formatting.clock($0.start, calendar: calendar))" }
    }

    private func delete(_ note: DayNote) {
        guard let removed = store.delete(id: note.id) else { return }
        let notes: DayNoteStore = store
        undoCenter?.register(message: "Note supprimée") { notes.restore(removed) }
    }

    private func addNote() {
        target = NoteEditTarget(id: UUID(), noteID: nil, day: Date(), sessionUID: nil)
    }

    private func subtitle(_ note: DayNote) -> String? {
        var parts: [String] = []
        if let mood = note.mood {
            parts.append("Humeur : \(mood.lowercased())")
        }
        if !note.tags.isEmpty {
            parts.append(note.tags.map { (t: String) -> String in return "#" + t }.joined(separator: " "))
        }
        if note.sessionUID != nil {
            parts.append("Liée à une session")
        }
        if parts.isEmpty { return nil }
        return parts.joined(separator: ". ")
    }
}
