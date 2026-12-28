import Foundation

/// Tient à jour les rappels qui dépendent du planning ou du calendrier, sans attendre que tu ouvres leur écran.
/// Lancé par `QuotidienSync` quand les données changent ou que l'app revient au premier plan.
@MainActor
enum ModuleReminderSync {
    /// Tes prochains créneaux et cours : un rappel tranquille les évite.
    private static var busy: [ShiftFact] = []

    private static var known: AppFacts?

    /// Les mêmes données ne sont pas relues pour chaque fonction.
    private static func know(_ facts: AppFacts, isFresh: Bool = false, now: Date, calendar: Calendar) {
        if !isFresh, known == facts { return }
        known = facts
        busy = facts.withoutLeaveShifts(calendar: calendar).withClassDays(from: now, days: 16, calendar: calendar).shifts.filter { $0.end > now.addingTimeInterval(-86_400) }
    }

    /// Comme `ModuleReminderScheduler.replace`, sans tomber en plein service.
    private static func calmly(_ moduleID: String, _ reminders: [ModuleReminder], canBeEarlier: Bool = true, now: Date, calendar: Calendar) async {
        await ModuleReminderScheduler.replace(moduleID: moduleID, with: ReminderMoment.free(reminders, shifts: busy, canBeEarlier: canBeEarlier, now: now, calendar: calendar), now: now, calendar: calendar)
    }

    static func run(facts: AppFacts, now: Date, calendar: Calendar) async {
        know(facts, isFresh: true, now: now, calendar: calendar)
        await ModuleReminderScheduler.removeDisabled()
        await syncShortNight(facts: facts, now: now, calendar: calendar)
        await syncTravel(facts: facts, now: now, calendar: calendar)
        await QuotaReminder.sync(facts: facts, now: now, calendar: calendar)
        await WakeAlarmService.sync(facts: facts, now: now, calendar: calendar)
        await LatePlanningReminderStore.sync(facts: facts, now: now, calendar: calendar)
        // Contrat fini, prolongé ou nouveau : l'envoi des heures s'arrête ou reprend.
        if SendHoursReminderScheduler.lastDay != facts.lastDay() {
            SendHoursReminderScheduler.lastDay = facts.lastDay()
            await SendHoursReminderScheduler().reschedule(enabled: ModuleFlag.isEnabled("send_hours_reminder"), now: now, calendar: calendar)
        }
        if ModuleFlag.isEnabled(MissedShiftReminder.moduleID) { await MissedShiftReminder.sync(facts: facts, now: now, calendar: calendar) }
        await LateEndReminder.sync(facts: facts, now: now, calendar: calendar)
        if ModuleFlag.isEnabled("weekend_preview") { await weekend(facts: facts, now: now, calendar: calendar) }
        if ModuleFlag.isEnabled("recaps") { await recaps(facts: facts, now: now, calendar: calendar) }
        await parcoursup(now: now, calendar: calendar)
        await jobHunt(now: now, calendar: calendar)
        await bigDay(facts: facts, now: now, calendar: calendar)
        await homework(facts: facts, now: now, calendar: calendar)
        await driving(facts: facts, now: now, calendar: calendar)
        await appointments(facts: facts, now: now, calendar: calendar)
        await todos(facts: facts, now: now, calendar: calendar)
        await subscriptions(now: now, calendar: calendar)
        if ModuleFlag.isEnabled("holiday_outlook") { await holidays(facts: facts, now: now, calendar: calendar) }
    }

    static func parcoursup(now: Date = Date(), calendar: Calendar = Calendar.current) async {
        guard ModuleFlag.isEnabled("parcoursup") else { return }
        await calmly("parcoursup", Parcoursup.reminders(data: ParcoursupData.load(), now: now, calendar: calendar), now: now, calendar: calendar)
    }

    static func homework(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async {
        guard ModuleFlag.isEnabled("homework") else { return }
        let classes: [ClassSlot] = ClassDayReader.classes(facts: facts, from: now, days: 8, calendar: calendar)
        await ModuleReminderScheduler.replace(moduleID: "homework", with: Homeworks.reminders(HomeworkData.load(), shifts: facts.shifts, classes: classes, now: now, calendar: calendar),
                                              now: now, calendar: calendar)
    }

    static func jobHunt(now: Date = Date(), calendar: Calendar = Calendar.current) async {
        guard ModuleFlag.isEnabled("job_hunt") else { return }
        await calmly("job_hunt", JobHunt.reminders(JobHuntData.load(), now: now, calendar: calendar), now: now, calendar: calendar)
    }

    static func bigDay(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async {
        guard ModuleFlag.isEnabled("big_day") else { return }
        know(facts, now: now, calendar: calendar)
        await calmly("big_day", BigDays.reminders(BigDaysData.load(), facts: facts, now: now, calendar: calendar), now: now, calendar: calendar)
    }

    static func subscriptions(now: Date = Date(), calendar: Calendar = Calendar.current) async {
        guard ModuleFlag.isEnabled(Subscriptions.moduleID) else { return }
        await calmly(Subscriptions.moduleID, Subscriptions.reminders(SubscriptionsData.load(), now: now, calendar: calendar), now: now, calendar: calendar)
    }

    static func driving(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async {
        guard ModuleFlag.isEnabled(Driving.moduleID) else { return }
        know(facts, now: now, calendar: calendar)
        await calmly(Driving.moduleID, Driving.reminders(DrivingData.load(), now: now, calendar: calendar), now: now, calendar: calendar)
    }

    static func todos(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async {
        guard ModuleFlag.isEnabled(Todos.moduleID) else { return }
        // Un rappel évite aussi tes cours.
        let whole: AppFacts = facts.withClassDays(from: now, days: 15, calendar: calendar)
        await ModuleReminderScheduler.replace(moduleID: Todos.moduleID, with: Todos.reminders(TodosData.load(), facts: whole, now: now, calendar: calendar), now: now, calendar: calendar)
    }

    static func appointments(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async {
        guard ModuleFlag.isEnabled(Appointments.moduleID) else { return }
        await ModuleReminderScheduler.replace(moduleID: Appointments.moduleID, with: Appointments.reminders(facts.shifts, lead: AppointmentLead.saved, now: now, calendar: calendar),
                                              now: now, calendar: calendar)
    }

    private static func syncShortNight(facts: AppFacts, now: Date, calendar: Calendar) async {
        guard ModuleFlag.isEnabled("short_night"), ShortNightSettings().notifyEnabled else { return }
        let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
        let active: Set<String> = Set(EcoleModules.ids.filter { ModuleFlag.isEnabled($0) })
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: snapshot, active: active, from: now, days: 14, calendar: calendar)
        let slots: [ShortNightSlot] = EcoleClasses.nightSlots(facts: facts, classes: classes, calendar: calendar)
        let list: [ModuleReminder] = EcoleReminders.shortNights(slots: slots, snapshot: snapshot, active: active, now: now, calendar: calendar)
        await ModuleReminderScheduler.replace(moduleID: "short_night", with: list, now: now, calendar: calendar)
    }

    private static func syncTravel(facts: AppFacts, now: Date, calendar: Calendar) async {
        guard ModuleFlag.isEnabled("travel_departure") else { return }
        let active: Set<String> = Set(EcoleModules.ids.filter { ModuleFlag.isEnabled($0) })
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: EcoleSnapshotLoader.load(), active: active,
                                                      from: now, days: 14, calendar: calendar)
        let shifts: [TravelShift] = EcoleClasses.travelShifts(facts: facts, classes: classes, calendar: calendar)
        await TravelReminderSync.run(facts: facts, shifts: shifts, known: [:], active: active)
    }

    /// La veille du premier jour de ta fin de semaine, et le dimanche pour la semaine qui vient, à l'heure choisie.
    static func weekend(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current, defaults: UserDefaults = UserDefaults.standard) async {
        let raw: String = defaults.string(forKey: "plt.weekend_preview.days") ?? "67"
        let hour: Int = (defaults.object(forKey: "plt.weekend_preview.hour") as? Int) ?? 18
        let selected: Set<Int> = Set(raw.compactMap { $0.wholeNumberValue })
        let isWeekOn: Bool = (defaults.object(forKey: "plt.weekend_preview.week") as? Bool) ?? true
        let full: AppFacts = facts.withClassDays(from: now, days: 16, calendar: calendar)
        let list: [ModuleReminder] = [WeekAheadRules.weekend(facts: full, selected: selected, hour: hour, now: now, calendar: calendar),
                                      isWeekOn ? WeekAheadRules.week(facts: full, hour: hour, now: now, calendar: calendar) : nil].compactMap { $0 }
        // Une heure réglée à la main reste la tienne.
        if defaults.object(forKey: "plt.weekend_preview.hour") != nil {
            await ModuleReminderScheduler.replace(moduleID: "weekend_preview", with: list, now: now, calendar: calendar)
            return
        }
        know(facts, now: now, calendar: calendar)
        await calmly("weekend_preview", list, now: now, calendar: calendar)
    }

    /// Le dimanche et le dernier jour du mois à 18 h. Un seul rappel le dimanche : celui des week-ends dit déjà la semaine qui vient.
    static func recaps(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current, defaults: UserDefaults = UserDefaults.standard) async {
        let weekendSaysIt: Bool = ModuleFlag.isEnabled("weekend_preview") && (defaults.object(forKey: "plt.weekend_preview.week") as? Bool) ?? true
        let list: [ModuleReminder] = RetroRules.reminders(facts: facts.withClassDays(from: now, days: 16, calendar: calendar),
                                                          announcesWeek: !weekendSaysIt, now: now, calendar: calendar)
        know(facts, now: now, calendar: calendar)
        // La rétro s'ouvre à 18 h : jamais avant.
        await calmly("recaps", list, canBeEarlier: false, now: now, calendar: calendar)
    }

    /// Trois jours avant chaque férié, à midi.
    static func holidays(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async {
        let year: Int = calendar.component(.year, from: now)
        let all: [BLHoliday] = BilansStats.holidays(year: year, calendar: calendar) + BilansStats.holidays(year: year + 1, calendar: calendar)
        let list: [ModuleReminder] = all.compactMap { (h: BLHoliday) -> ModuleReminder? in
            guard let eve = calendar.date(byAdding: .day, value: -3, to: h.date),
                  let date = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: eve) else { return nil }
            return ModuleReminder(key: "\(Int(h.date.timeIntervalSince1970))", date: date, title: "Férié bientôt : \(h.name)",
                                  body: WeekAheadRules.holiday(h.date, facts: facts, calendar: calendar))
        }
        know(facts, now: now, calendar: calendar)
        await calmly("holiday_outlook", list, now: now, calendar: calendar)
    }
}
