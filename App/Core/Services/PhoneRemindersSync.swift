import EventKit
import Foundation
import SwiftData
import UIKit

extension Notification.Name {
    /// « À faire » vient de changer depuis Rappels.
    static let pltTodosSynced: Notification.Name = Notification.Name("plt.todos.synced")
}

/// Tient « À faire » et la liste « Life Tracker » de Rappels ensemble. Les autres listes ne sont jamais lues.
@MainActor
enum PhoneRemindersSync {
    /// Le même accès du début à la fin : il prévient aussi des changements (`EKEventStoreChanged`).
    private static let store: EKEventStore = EKEventStore()
    private static var isRunning: Bool = false
    private static var isAskedAgain: Bool = false

    static var isAuthorized: Bool { return EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    /// Demande l'accès si besoin, et crée la liste. Faux : refusé, ou liste impossible à créer.
    static func connect() async -> Bool {
        if !isAuthorized { _ = try? await store.requestFullAccessToReminders() }
        guard isAuthorized else { return false }
        if list() != nil { return true }
        guard let source = store.defaultCalendarForNewReminders()?.source else { return false }
        let made: EKCalendar = EKCalendar(for: .reminder, eventStore: store)
        made.title = PhoneReminders.listName
        made.source = source
        do {
            try store.saveCalendar(made, commit: true)
            return true
        } catch {
            return false
        }
    }

    static func run() async {
        if isRunning {
            isAskedAgain = true
            return
        }
        isRunning = true
        defer { isRunning = false }
        repeat {
            isAskedAgain = false
            await pass()
        } while isAskedAgain
    }

    /// L'app se ferme : ce qui vient d'être coché ou déplacé part dans Rappels.
    static func runBeforeLeaving() {
        guard isFollowed else { return }
        let box: LeavingTask = LeavingTask()
        box.id = UIApplication.shared.beginBackgroundTask(withName: "plt.reminders") { MainActor.assumeIsolated { box.end() } }
        Task { @MainActor in
            await run()
            box.end()
        }
    }

    private static var isFollowed: Bool {
        return ModuleFlag.isEnabled(Todos.moduleID) && TodosData.load().phone != nil && isAuthorized
    }

    private static func list() -> EKCalendar? {
        return store.calendars(for: .reminder).first { $0.title.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(PhoneReminders.listName) == .orderedSame }
    }

    private static func pass() async {
        // Liste introuvable : on ne touche à rien.
        guard isFollowed, let list = list() else { return }
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let since: Date = now.addingTimeInterval(-31 * 86_400)
        let open: NSPredicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: [list])
        let done: NSPredicate = store.predicateForCompletedReminders(withCompletionDateStarting: since, ending: nil, calendars: [list])
        // Une lecture ratée n'est pas une liste vide.
        guard let first = await read(open, from: store, calendar: calendar), let second = await read(done, from: store, calendar: calendar) else { return }
        let before: TodosData = TodosData.load()
        let change: PhoneReminders.Change = PhoneReminders.merge(first + second, into: before, now: now, calendar: calendar)
        if change.data != before {
            change.data.save()
            NotificationCenter.default.post(name: .pltTodosSynced, object: nil)
            if change.data.items != before.items { await follow() }
        }
        write(change.edits, calendar: calendar)
    }

    private static func follow() async {
        guard let container = try? IntentStore.sharedContainer(),
              let facts = try? FactsBuilder.load(context: container.mainContext, base: AppSettings().calculationBase) else { return }
        await TodoReminder.changed(facts: facts)
    }

    /// Hors de l'acteur principal : EventKit répond sur son propre fil.
    private nonisolated static func read(_ predicate: NSPredicate, from store: EKEventStore, calendar: Calendar) async -> [PhoneReminder]? {
        return await withCheckedContinuation { (continuation: CheckedContinuation<[PhoneReminder]?, Never>) in
            store.fetchReminders(matching: predicate) { (found: [EKReminder]?) in
                continuation.resume(returning: found.map { $0.compactMap { one($0, calendar: calendar) } })
            }
        }
    }

    private nonisolated static func one(_ item: EKReminder, calendar: Calendar) -> PhoneReminder? {
        let title: String = (item.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { return nil }
        var result: PhoneReminder = PhoneReminder(id: item.calendarItemIdentifier, title: title, isDone: item.isCompleted)
        if let due = item.dueDateComponents, let date = (due.calendar ?? calendar).date(from: due) {
            result.day = calendar.startOfDay(for: date)
            if due.hour != nil { result.minutes = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date) }
        }
        result.rings = result.minutes != nil && (item.alarms ?? []).contains { $0.absoluteDate != nil || $0.structuredLocation == nil }
        return result
    }

    private static func write(_ edits: [PhoneReminder], calendar: Calendar) {
        if edits.isEmpty { return }
        for edit in edits {
            guard let item = store.calendarItem(withIdentifier: edit.id) as? EKReminder, let old = one(item, calendar: calendar) else { continue }
            if old.title != edit.title { item.title = edit.title }
            if old.day != edit.day || old.minutes != edit.minutes { move(item, to: edit, calendar: calendar) }
            if old.isDone != edit.isDone { item.isCompleted = edit.isDone }
            // Raté : la prochaine ouverture réessaie, l'écart est toujours là.
            try? store.save(item, commit: false)
        }
        try? store.commit()
    }

    private static func move(_ item: EKReminder, to edit: PhoneReminder, calendar: Calendar) {
        // Une alarme liée à un endroit reste.
        for alarm in item.alarms ?? [] where alarm.structuredLocation == nil { item.removeAlarm(alarm) }
        guard let day = edit.day else {
            item.dueDateComponents = nil
            return
        }
        var due: DateComponents = calendar.dateComponents([.year, .month, .day], from: day)
        if let minutes = edit.minutes {
            due.hour = minutes / 60
            due.minute = minutes % 60
            if let date = calendar.date(from: due) { item.addAlarm(EKAlarm(absoluteDate: date)) }
        }
        item.dueDateComponents = due
    }
}

/// Le temps accordé par iOS pour finir, rendu une seule fois.
@MainActor
private final class LeavingTask {
    var id: UIBackgroundTaskIdentifier = .invalid

    func end() {
        if id == .invalid { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
