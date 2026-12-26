import SwiftUI

/// Reprogramme les rappels du quotidien quand les données changent, puis laisse le coordinateur retirer ce qui gêne.
/// Invisible, posé derrière l'Accueil.
struct QuotidienSync: View {
    var body: some View {
        FactsReader { facts in
            QuotidienSyncTask(facts: facts)
        }
        .accessibilityHidden(true)
    }
}

private struct QuotidienSyncTask: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var context
    let facts: AppFacts

    private struct Key: Equatable {
        let facts: AppFacts
        let enabled: Set<String>
        let phase: ScenePhase
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .task(id: Key(facts: facts, enabled: modules.enabledIDs, phase: scenePhase)) {
                SeenShifts.settle(facts: facts, in: context)
                await QuotidienReminders.syncAll(facts: facts)
            }
    }
}

@MainActor
enum QuotidienReminders {
    static func syncAll(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async {
        for id in ["morning_brief", "end_of_day_countdown", "departure_checklist", "badge_reminder", "vacation_prep"] {
            await ModuleReminderScheduler.replace(moduleID: id, with: reminders(for: id, facts: facts, now: now, calendar: calendar),
                                                  now: now, calendar: calendar)
        }
        await ModuleReminderSync.run(facts: facts, now: now, calendar: calendar)
        if !ModuleFlag.isEnabled("vacation_mode") { NotificationCoordinator.cancel(moduleID: "vacation_mode", key: "reprise") }
        if !ModuleFlag.isEnabled("focus") { NotificationCoordinator.cancel(moduleID: "focus", key: "fin") }
        await NotificationCoordinator.sweep(calendar: calendar)
    }

    /// Un seul module, après un réglage dans son écran.
    static func sync(_ id: String, facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async {
        await ModuleReminderScheduler.replace(moduleID: id, with: reminders(for: id, facts: facts, now: now, calendar: calendar),
                                              now: now, calendar: calendar)
        await NotificationCoordinator.sweep(calendar: calendar)
    }

    /// Taf et cours du jour, et l'heure de départ quand « Pars maintenant » est actif.
    static func brief(facts: AppFacts, settings: QuoBriefSettings, now: Date, calendar: Calendar) -> [ModuleReminder] {
        let travel: TravelSettings? = ModuleFlag.isEnabled("travel_departure") ? TravelSettingsStore.shared.settings : nil
        let name: String? = FirstName.shown(typed: UserDefaults.standard.string(forKey: FirstName.key) ?? "",
                                            planning: UserDefaults.standard.string(forKey: FirstName.planningKey) ?? "")
        let homework: [Homework] = ModuleFlag.isEnabled("homework") ? HomeworkData.load().items : []
        let bigDays: [BigDay] = ModuleFlag.isEnabled("big_day") ? BigDaysData.load().days : []
        let lessons: [DrivingLesson] = ModuleFlag.isEnabled(Driving.moduleID) ? DrivingData.load().lessons : []
        let preferences: NotificationPreferences = NotificationPreferencesStore().effective()
        return QuoBriefRules.reminders(facts: facts.withClassDays(from: now, days: 8, calendar: calendar), settings: settings,
                                       title: name.map { "Bonjour \($0)" } ?? "Ta journée",
                                       now: now, calendar: calendar,
                                       isQuiet: { DetectionNotificationRules.isQuietHour($0, calendar: calendar, preferences: preferences) }, departure: { (shift: ShiftFact) -> Date? in
            guard let travel, let place = shift.placeID, facts.place(place)?.type != .domicile else { return nil }
            return TravelDepartureRules.departure(shiftStart: shift.start,
                                                  travelSeconds: HomeTravel.estimate(to: place, arrival: shift.start, places: facts.places,
                                                                                     settings: travel, calendar: calendar).seconds,
                                                  marginMinutes: travel.marginMinutes)
        }, extra: { (day: Date) -> String? in QuoBriefRules.special(day: day, homework: homework, bigDays: bigDays, lessons: lessons, calendar: calendar) })
    }

    private static func reminders(for id: String, facts: AppFacts, now: Date, calendar: Calendar) -> [ModuleReminder] {
        guard ModuleFlag.isEnabled(id) else { return [] }
        switch id {
        case "morning_brief":
            return brief(facts: facts, settings: QuoStores.brief.load(defaultValue: QuoBriefSettings()), now: now, calendar: calendar)
        case "end_of_day_countdown":
            let known: AppFacts = HoursWaiting.asClocked(facts.withClassDays(from: now, days: 2, calendar: calendar), now: now, calendar: calendar)
            guard let end = QuoCountdownRules.nextEnd(facts: known, now: now, calendar: calendar) else { return [] }
            return QuoCountdownRules.reminders(end: end, enabled: QuoStores.countdownThresholds(), now: now)
        case "departure_checklist":
            return QuoChecklistRules.reminders(list: QuoStores.checklist.load(defaultValue: QuoChecklist()),
                                               facts: facts.withClassDays(from: now, days: 8, calendar: calendar), now: now, calendar: calendar)
        case "badge_reminder":
            return badgeReminders(facts: facts)
        case "vacation_prep":
            let active: Set<String> = Set(ModuleRegistry.all.map { $0.id }.filter { ModuleFlag.isEnabled($0) })
            return QuoPrepRules.reminder(QuoStores.prep.load(defaultValue: QuoPrepData()), active: active, now: now, calendar: calendar)
        default:
            return []
        }
    }

    private static func badgeReminders(facts: AppFacts) -> [ModuleReminder] {
        let settings: QuoBadgeData = QuoStores.badge.load(defaultValue: QuoBadgeData())
        guard settings.remindsArrival, let s = facts.running, s.activity == .work else { return [] }
        return [ModuleReminder(key: "arrivee", date: QuoBadgeRules.arrivalReminderDate(start: s.start, delayMinutes: settings.delayMinutes),
                               title: "Pense à badger", body: "T'es arrivé, un petit badge et c'est réglé.")]
    }
}
