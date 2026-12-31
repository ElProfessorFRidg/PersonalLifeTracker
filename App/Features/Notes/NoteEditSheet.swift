import SwiftUI
import SwiftData

/// Feuille d'ajout et de modification d'une note. Porte sa NavigationStack et un bouton Fermer.
/// Enregistrer, modifier et supprimer passent par UndoCenter.
struct NoteEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(\.modelContext) private var context

    let target: NoteEditTarget

    private let store: DayNoteStore = DayNoteStore.shared

    @State private var day: Date
    @State private var text: String = ""
    @State private var tagsText: String = ""
    @State private var sessionUID: UUID?
    @State private var mood: String = ""
    @State private var loaded: Bool = false
    @State private var showDeleteDialog: Bool = false
    @State private var showCloseDialog: Bool = false
    @State private var isDone: Bool = false
    /// Ce que la feuille affichait à l'ouverture : fermer sans rien changer ne demande rien.
    @State private var opened: [String] = []
    @FocusState private var isWriting: Bool

    init(target: NoteEditTarget) {
        self.target = target
        _day = State(initialValue: target.day)
        _sessionUID = State(initialValue: target.sessionUID)
    }

    private var calendar: Calendar { return Calendar.current }
    private var isEditing: Bool { return target.noteID != nil }

    private var isTooLong: Bool {
        return text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).count > DayNotesRules.maxTextLength
    }

    private var canSave: Bool {
        return DayNotesRules.isValid(text: text) && !isTooLong
    }

    private var values: [String] {
        return [text, tagsText, mood, sessionUID?.uuidString ?? "", Formatting.dayTitle(day, calendar: calendar)]
    }

    /// Une nouvelle note sans texte ni tag n'a rien à perdre.
    private var hasChanges: Bool {
        if isDone || !loaded || values == opened { return false }
        return isEditing || !text.isEmpty || !tagsText.isEmpty
    }

    private var daySessions: [WorkSession] {
        let near: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>.near(FactPeriods.day(day, calendar: calendar)))) ?? []
        return near.filter { (s: WorkSession) -> Bool in
            return calendar.isDate(s.startDate, inSameDayAs: day)
        }
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: isEditing ? "Modifier la note" : "Nouvelle note") {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    DatePicker("Jour", selection: $day, in: ...Date(), displayedComponents: .date)
                        .frame(minHeight: 44)
                        .environment(\.locale, Locale(identifier: "fr_FR"))
                    PLTTextField("Une phrase sur ta journée", text: $text, axis: .vertical)
                        .lineLimit(2...6)
                        .textFieldStyle(.plt)
                        .focused($isWriting)
                        .accessibilityLabel("Texte de la note")
                    if text.count * 10 > DayNotesRules.maxTextLength * 8 {
                        DOMention(text: "\(text.count) sur \(DayNotesRules.maxTextLength) signes")
                    }
                    PLTTextField("Tags, séparés par des virgules", text: $tagsText)
                        .textInputAutocapitalization(.never)
                        .textFieldStyle(.plt)
                        .accessibilityLabel("Tags de la note")
                    PLTTagHints(text: $tagsText, known: store.notes.sorted { $0.day > $1.day }.flatMap { $0.tags })
                    Picker("Humeur", selection: $mood) {
                        Text("Sans").tag("")
                        ForEach(DayNotesRules.moods, id: \.self) { (m: String) in
                            Text(m).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Humeur du jour")
                    if !daySessions.isEmpty {
                        PLTPickerRow("Session liée", selection: $sessionUID) {
                            Text("Aucune").tag(Optional<UUID>.none)
                            ForEach(daySessions) { (s: WorkSession) in
                                Text(sessionLabel(s)).tag(Optional<UUID>.some(s.uid))
                            }
                        }
                    }
                }

                Button("Enregistrer") { save() }
                    .buttonStyle(.pltPrimary)
                    .disabled(!canSave)

                if isEditing {
                    Button("Supprimer cette note", role: .destructive) { showDeleteDialog = true }
                        .buttonStyle(.pltText)
                        .frame(maxWidth: .infinity)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { close() }
                }
            }
            .confirmationDialog("Garder tes changements ?", isPresented: $showCloseDialog, titleVisibility: .visible) {
                if canSave {
                    Button("Enregistrer") { save() }
                }
                Button("Abandonner", role: .destructive) { dismiss() }
                Button("Annuler", role: .cancel) { }
            }
            .confirmationDialog("Supprimer cette note ?", isPresented: $showDeleteDialog, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) { deleteNote() }
                Button("Annuler", role: .cancel) { }
            }
            .onAppear { loadIfNeeded() }
            .onChange(of: day) { dropForeignSession() }
            .scrollDismissesKeyboard(.interactively)
        }
        .interactiveDismissDisabled(hasChanges)
    }

    private func close() {
        if hasChanges {
            showCloseDialog = true
        } else {
            dismiss()
        }
    }

    /// Un autre jour, ou une session supprimée : le lien ne vaut plus rien.
    private func dropForeignSession() {
        guard let uid = sessionUID, !daySessions.contains(where: { (s: WorkSession) -> Bool in s.uid == uid }) else { return }
        sessionUID = nil
    }

    private func sessionLabel(_ s: WorkSession) -> String {
        let start: String = Formatting.clock(s.startDate, calendar: s.calendar)
        return "\(s.activity.title) dès \(start)"
    }

    private func loadIfNeeded() {
        if loaded { return }
        loaded = true
        if let id = target.noteID, let note = store.note(id: id) {
            text = note.text
            tagsText = DayNotesRules.tagsText(note.tags)
            day = note.day
            sessionUID = note.sessionUID
            mood = note.mood ?? ""
        }
        dropForeignSession()
        opened = values
        if !isEditing { isWriting = true }
    }

    private func save() {
        // Un second toucher pendant la fermeture n'ajoute pas la note deux fois.
        if isDone || !canSave { return }
        isDone = true
        let tags: [String] = DayNotesRules.parseTags(tagsText)
        let cal: Calendar = calendar
        let center: UndoCenter? = undoCenter
        let notes: DayNoteStore = store
        let chosenMood: String? = mood.isEmpty ? nil : mood
        if let id = target.noteID {
            if let old = notes.update(id: id, day: day, text: text, tags: tags, sessionUID: sessionUID, mood: chosenMood, calendar: cal) {
                center?.register(message: "Note modifiée") {
                    notes.restore(old)
                }
            }
        } else {
            if let created = notes.add(day: day, text: text, tags: tags, sessionUID: sessionUID, mood: chosenMood, calendar: cal) {
                let createdID: UUID = created.id
                center?.register(message: "Note ajoutée") {
                    _ = notes.delete(id: createdID)
                }
            }
        }
        dismiss()
    }

    private func deleteNote() {
        guard !isDone, let id = target.noteID else { return }
        isDone = true
        let center: UndoCenter? = undoCenter
        let notes: DayNoteStore = store
        if let removed = notes.delete(id: id) {
            center?.register(message: "Note supprimée") {
                notes.restore(removed)
            }
        }
        dismiss()
    }
}
