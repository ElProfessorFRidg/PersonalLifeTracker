import Foundation
import SwiftData

/// Fichiers des modules du quotidien.
enum QuoStores {
    static let brief: JSONFileStore<QuoBriefSettings> = JSONFileStore(fileName: "module_morning_brief.json")
    static let checklist: JSONFileStore<QuoChecklist> = JSONFileStore(fileName: "module_departure_checklist.json")
    static let badge: JSONFileStore<QuoBadgeData> = JSONFileStore(fileName: "module_badge_reminder.json")
    static let roughDays: JSONFileStore<[RoughDay]> = JSONFileStore(fileName: "module_rough_day.json")
    static let delays: JSONFileStore<[QuoDelay]> = JSONFileStore(fileName: "module_delay_log.json")
    static let prep: JSONFileStore<QuoPrepData> = JSONFileStore(fileName: "module_vacation_prep.json")
    static let garden: JSONFileStore<[FocusPlant]> = JSONFileStore(fileName: "module_focus_garden.json")

    static let countdownKey: String = "plt.end_of_day_countdown.thresholds"

    /// Seuils du compte à rebours, tous actifs au départ.
    static func countdownThresholds(defaults: UserDefaults = UserDefaults.standard) -> Set<Int> {
        guard let raw = defaults.string(forKey: countdownKey) else { return Set(QuoCountdownRules.thresholds) }
        return Set(raw.split(separator: ",").compactMap { Int($0) })
    }

    static func setCountdownThresholds(_ value: Set<Int>, defaults: UserDefaults = UserDefaults.standard) {
        defaults.set(value.sorted().map { String($0) }.joined(separator: ","), forKey: countdownKey)
    }
}

/// Rappels liés à une session détectée app fermée : appelé par DetectionNotifier à chaque arrivée et départ.
enum QuoBackgroundReminders {
    @MainActor
    static func sessionBoundDetected(kind: DetectionNotificationKind, placeType: PlaceType, bound: Date,
                                     context: ModelContext, now: Date, calendar: Calendar) {
        if VacationPauseStore().isPaused(now: now) { return }
        QuotaReminder.sessionChanged(context: context, now: now, calendar: calendar)
        LateEndReminder.sessionChanged(context: context, now: now, calendar: calendar)
        let badgeOn: Bool = placeType == .taf && ModuleFlag.isEnabled("badge_reminder")
        let countdownOn: Bool = ModuleFlag.isEnabled("end_of_day_countdown")
        if !badgeOn && !countdownOn { return }

        var badge: [ModuleReminder] = []
        var countdown: [ModuleReminder] = []
        let soon: Date = now.addingTimeInterval(60)
        let settings: QuoBadgeData = QuoStores.badge.load(defaultValue: QuoBadgeData())
        switch kind {
        case .arrival:
            if settings.remindsArrival {
                let date: Date = max(soon, QuoBadgeRules.arrivalReminderDate(start: bound, delayMinutes: settings.delayMinutes))
                badge.append(ModuleReminder(key: "arrivee", date: date, title: "Pense à badger", body: "T'es arrivé, un petit badge et c'est réglé."))
            }
            if countdownOn {
                countdown = countdownReminders(placeType: placeType, start: bound, context: context, now: now)
            }
        case .departure:
            // La session est finie : plus de compte à rebours, et un dernier rappel de badge.
            if settings.remindsDeparture {
                badge.append(ModuleReminder(key: "depart", date: soon, title: "T'as badgé en partant ?", body: "Pense au pointage de sortie."))
            }
        }
        let badgeReminders: [ModuleReminder] = badge
        let countdownList: [ModuleReminder] = countdown
        Task {
            if badgeOn { await ModuleReminderScheduler.replace(moduleID: "badge_reminder", with: badgeReminders, now: now, calendar: calendar) }
            if countdownOn { await ModuleReminderScheduler.replace(moduleID: "end_of_day_countdown", with: countdownList, now: now, calendar: calendar) }
            await NotificationCoordinator.sweep(calendar: calendar)
        }
    }

    /// App fermée : seulement la fin prévue au planning. L'habitude est ajoutée à l'ouverture de l'app.
    @MainActor
    private static func countdownReminders(placeType: PlaceType, start: Date, context: ModelContext, now: Date) -> [ModuleReminder] {
        let descriptor: FetchDescriptor<PlannedShift> = FetchDescriptor<PlannedShift>(
            predicate: #Predicate<PlannedShift> { $0.end > start })
        let shifts: [ShiftFact] = ((try? context.fetch(descriptor)) ?? []).map { (s: PlannedShift) -> ShiftFact in
            ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, note: s.note)
        }
        var facts: AppFacts = AppFacts()
        facts.shifts = shifts
        let planned: [ShiftFact] = ClassDayReader.planned(facts: facts, from: start, days: 1, calendar: Calendar.current)
        guard let end = DaySummary.plannedEnd(sessionStart: start, activity: placeType.defaultActivity, shifts: planned) else { return [] }
        return QuoCountdownRules.reminders(end: end, enabled: QuoStores.countdownThresholds(), now: now)
    }
}
