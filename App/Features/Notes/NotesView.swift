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
        let all: [DayNote] = store.notes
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
                FactsReader { facts in
                    PLTStarterList(title: "Tes dernières journées", items: Starters.notes(facts: facts, now: Date(), calendar: calendar)) { (item: Starter) in
                        target = NoteEditTarget(id: UUID(), noteID: nil, day: item.start, sessionUID: item.sourceID)
                    }
                }
            } else if groups.isEmpty {
                DOMention(text: "Aucune note ne contient « \(query) ».")
            } else {
                ForEach(groups, id: \.day) { (group: DayNoteGroup) in
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        PLTSectionHeader(title: DonneesText.capitalized(DonneesText.dayTitle(group.day, calendar: calendar)))
                        PLTListGroup {
                            ForEach(Array(group.notes.enumerated()), id: \.element.id) { item in
                                PLTRow(title: item.element.text,
                                       subtitle: subtitle(item.element),
                                       showsChevron: true,
                                       showsSeparator: item.offset < group.notes.count - 1,
                                       action: {
                                           target = NoteEditTarget(id: item.element.id, noteID: item.element.id,
                                                                   day: item.element.day, sessionUID: item.element.sessionUID)
                                       })
                                .pltSwipeActions([PLTSwipeAction(title: "Supprimer", symbol: "trash", isDestructive: true) { delete(item.element) }])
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
