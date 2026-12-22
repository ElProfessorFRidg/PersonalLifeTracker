import SwiftUI

/// Démarrer et finir une pause : les mêmes gestes sur l'Accueil, dans le détail et dans Pauses. Renvoie une erreur courte, ou nil.
@MainActor
enum SessionBreaks {
    static func start(_ session: WorkSession, modules: ModuleStore, undo: UndoCenter?) -> String? {
        do {
            let created: BreakRecord = try BreakStore.shared.start(sessionUID: session.uid)
            undo?.register(message: "Pause démarrée") {
                _ = BreakStore.shared.delete(id: created.id)
            }
        } catch {
            return "Une pause est déjà en cours."
        }
        syncReminder(session, modules: modules)
        return nil
    }

    static func stop(_ session: WorkSession, modules: ModuleStore, undo: UndoCenter?) -> String? {
        guard let before = BreakStore.shared.runningBreak(for: session.uid),
              (try? BreakStore.shared.stop(sessionUID: session.uid)) != nil else { return "Aucune pause en cours." }
        undo?.register(message: "Pause terminée") {
            BreakStore.shared.restore(before)
        }
        syncReminder(session, modules: modules)
        return nil
    }

    /// Planifie ou annule le rappel de cette session (une seule fois par session, jamais pendant une pause ni les examens).
    static func syncReminder(_ session: WorkSession, modules: ModuleStore) {
        let settings: BreakSettingsStore = BreakSettingsStore.shared
        var reminders: [ModuleReminder] = []
        let intervals: [BreakInterval] = BreakStore.shared.breaks(for: session.uid).map { $0.interval }
        let quiet: Bool = modules.isActive("exam_mode") && ExamMode.isActive()
        if settings.mode == .reminder, session.endDate == nil, !quiet, !settings.hasReminded(sessionUID: session.uid),
           let date = BreaksRules.reminderDate(sessionStart: session.startDate, sessionEnd: session.endDate,
                                               breaks: intervals, afterHours: settings.reminderHours) {
            if date <= Date() {
                settings.markReminded(sessionUID: session.uid)
            } else {
                reminders.append(ModuleReminder(key: session.uid.uuidString, date: date, title: "Une pause ?",
                                                body: BreaksRules.reminderMessage(hours: settings.reminderHours)))
            }
        }
        Task {
            await ModuleReminderScheduler.replace(moduleID: "breaks", with: reminders)
        }
    }
}
