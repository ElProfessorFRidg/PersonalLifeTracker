import SwiftUI

/// Démarrer et finir une pause : les mêmes gestes sur l'Accueil, dans le détail et dans Pauses. Renvoie une erreur courte, ou nil.
@MainActor
enum SessionBreaks {
    static func start(_ session: WorkSession, undo: UndoCenter?) -> String? {
        guard session.endDate == nil else { return "La session est finie. Ajoute la pause à la main." }
        do {
            let created: BreakRecord = try BreakStore.shared.start(sessionUID: session.uid)
            undo?.register(message: "Pause démarrée") {
                _ = BreakStore.shared.delete(id: created.id)
                didChange()
            }
        } catch {
            return "Une pause est déjà en cours."
        }
        didChange()
        return nil
    }

    static func stop(_ session: WorkSession, undo: UndoCenter?) -> String? {
        guard let before = BreakStore.shared.runningBreak(for: session.uid),
              (try? BreakStore.shared.stop(sessionUID: session.uid)) != nil else { return "Aucune pause en cours." }
        let uid: UUID = session.uid
        undo?.register(message: "Pause terminée") {
            // Une autre pause a pu démarrer depuis : jamais deux en même temps.
            guard BreakStore.shared.runningBreak(for: uid) == nil else { return }
            BreakStore.shared.restore(before)
            didChange()
        }
        didChange()
        return nil
    }

    /// Une pause change les heures partout : widgets, activité en direct et rappel suivent.
    static func didChange() {
        LiveActivityService.sessionDidChange()
    }

    // MARK: Fin de session

    /// Ferme la pause en cours à l'heure de fin. Une pause commencée après cette heure n'a pas existé.
    static func close(sessionUID: UUID, at end: Date, store: BreakStore = BreakStore.shared) {
        guard let running = store.runningBreak(for: sessionUID) else { return }
        if running.start >= end {
            _ = store.delete(id: running.id)
        } else {
            _ = try? store.stop(sessionUID: sessionUID, now: end)
        }
    }

    /// Session arrêtée par une zone, Siri ou l'activité en direct : sa pause ne doit pas rester ouverte.
    static func closeFinished(_ sessions: [SessionFact], store: BreakStore = BreakStore.shared) {
        for open in store.records.filter({ $0.end == nil }) {
            guard let end = sessions.first(where: { $0.id == open.sessionUID })?.end else { continue }
            close(sessionUID: open.sessionUID, at: end, store: store)
        }
    }

    // MARK: Rappel

    private static var planned: [ModuleReminder]? = nil
    private static var tail: Task<Void, Never>? = nil

    /// Planifie ou annule le rappel de la session en cours (une seule fois par session, jamais pendant une pause ni les examens).
    /// Appelé après chaque changement par LiveActivityService.
    static func syncReminder(running: SessionFact?) {
        var reminders: [ModuleReminder] = []
        if let session = running, let reminder = reminder(for: session) { reminders.append(reminder) }
        if planned == reminders { return }
        planned = reminders
        let previous: Task<Void, Never>? = tail
        tail = Task {
            await previous?.value
            await ModuleReminderScheduler.replace(moduleID: "breaks", with: reminders)
        }
    }

    /// Après un réglage ou une autorisation : le rappel est reposé même s'il n'a pas changé.
    static func reschedule() {
        planned = nil
        didChange()
    }

    private static func reminder(for session: SessionFact) -> ModuleReminder? {
        let settings: BreakSettingsStore = BreakSettingsStore.shared
        let quiet: Bool = ModuleFlag.isEnabled("exam_mode") && ExamMode.isActive()
        guard ModuleFlag.isEnabled("breaks"), settings.mode == .reminder, !quiet, !settings.hasReminded(sessionUID: session.id) else { return nil }
        let intervals: [BreakInterval] = BreakStore.shared.breaks(for: session.id).map { $0.interval }
        guard let date = BreaksRules.reminderDate(sessionStart: session.start, sessionEnd: session.end, breaks: intervals,
                                                  afterHours: settings.reminderHours) else { return nil }
        if date <= Date() {
            settings.markReminded(sessionUID: session.id)
            return nil
        }
        return ModuleReminder(key: session.id.uuidString, date: date, title: "Une pause ?",
                              body: BreaksRules.reminderMessage(hours: settings.reminderHours))
    }
}
