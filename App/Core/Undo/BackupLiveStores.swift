import Foundation

/// Les pauses et les notes sont gardées en mémoire par leur magasin : après une restauration, on le remet d'accord avec le fichier,
/// sinon la prochaine écriture effacerait ce qui vient de revenir. Fil principal.
enum BackupLiveStores {
    static func syncWithFiles() {
        let breaks: [BreakRecord] = JSONFileStore<[BreakRecord]>(fileName: "breaks.json").load(defaultValue: [])
        let notes: [DayNote] = JSONFileStore<[DayNote]>(fileName: "day_notes.json").load(defaultValue: [])

        let breakIDs: Set<UUID> = Set(breaks.map { $0.id })
        for old in BreakStore.shared.records where !breakIDs.contains(old.id) { BreakStore.shared.delete(id: old.id) }
        for item in breaks where !BreakStore.shared.records.contains(item) { BreakStore.shared.restore(item) }

        SchoolTimetableStore.shared.reload()
        PlaceIconStore.shared.reload()
        BreakSettingsStore.shared.reload()
        TravelSettingsStore.shared.reload()

        let noteIDs: Set<UUID> = Set(notes.map { $0.id })
        for old in DayNoteStore.shared.notes where !noteIDs.contains(old.id) { DayNoteStore.shared.delete(id: old.id) }
        for item in notes where !DayNoteStore.shared.notes.contains(item) { DayNoteStore.shared.restore(item) }
    }
}
