import Foundation

/// Tient à jour les rappels qui dépendent du planning ou du calendrier, sans attendre que tu ouvres leur écran.
/// Lancé par `QuotidienSync` quand les données changent ou que l'app revient au premier plan.
@MainActor
enum ModuleReminderSync {
    static func run(facts: AppFacts, now: Date, calendar: Calendar) async {
        await ModuleReminderScheduler.removeDisabled()
        await syncShortNight(facts: facts, now: now, calendar: calendar)
        await syncTravel(facts: facts, now: now, calendar: calendar)
        await QuotaReminder.sync(facts: facts, now: now, calendar: calendar)
        await WakeAlarmService.sync(facts: facts, now: now, calendar: calendar)
        await LatePlanningReminderStore.sync(facts: facts, now: now, calendar: calendar)
        if ModuleFlag.isEnabled(MissedShiftReminder.moduleID) { await MissedShiftReminder.sync(facts: facts, now: now, calendar: calendar) }
        if ModuleFlag.isEnabled("weekend_preview") { await weekend(now: now, calendar: calendar) }
        if ModuleFlag.isEnabled("recaps") { await recaps(now: now, calendar: calendar) }
        if ModuleFlag.isEnabled("holiday_outlook") { await holidays(now: now, calendar: calendar) }
    }

    private static func syncShortNight(facts: AppFacts, now: Date, calendar: Calendar) async {
        guard ModuleFlag.isEnabled("short_night"), ShortNightSettings().notifyEnabled else { return }
        let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
        let active: Set<String> = Set(EcoleModules.ids.filter { ModuleFlag.isEnabled($0) })
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: snapshot, active: active, from: now, days: 14, calendar: calendar)
        let slots: [ShortNightSlot] = EcoleClasses.nightSlots(facts: facts, classes: classes)
        let list: [ModuleReminder] = EcoleReminders.shortNights(slots: slots, snapshot: snapshot, active: active, now: now, calendar: calendar)
        await ModuleReminderScheduler.replace(moduleID: "short_night", with: list, now: now, calendar: calendar)
    }

    private static func syncTravel(facts: AppFacts, now: Date, calendar: Calendar) async {
        guard ModuleFlag.isEnabled("travel_departure") else { return }
        let active: Set<String> = Set(EcoleModules.ids.filter { ModuleFlag.isEnabled($0) })
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: EcoleSnapshotLoader.load(), active: active,
                                                      from: now, days: 14, calendar: calendar)
        let shifts: [TravelShift] = EcoleClasses.travelShifts(facts: facts, classes: classes)
        await TravelReminderSync.run(facts: facts, shifts: shifts, known: [:], active: active)
    }

    /// La veille du premier jour de ta fin de semaine, à l'heure choisie.
    static func weekend(now: Date = Date(), calendar: Calendar = Calendar.current, defaults: UserDefaults = UserDefaults.standard) async {
        let raw: String = defaults.string(forKey: "plt.weekend_preview.days") ?? "67"
        let hour: Int = (defaults.object(forKey: "plt.weekend_preview.hour") as? Int) ?? 18
        let selected: Set<Int> = Set(raw.compactMap { $0.wholeNumberValue })
        var list: [ModuleReminder] = []
        let block: [Date] = BilansStats.nextBlock(selected: selected, from: now.addingTimeInterval(86_400), calendar: calendar)
        if let first = block.first, let eve = calendar.date(byAdding: .day, value: -1, to: first),
           let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: eve) {
            list.append(ModuleReminder(key: "eve", date: date, title: "Ta fin de semaine", body: "Regarde ce qui t'attend."))
        }
        await ModuleReminderScheduler.replace(moduleID: "weekend_preview", with: list, now: now, calendar: calendar)
    }

    /// Le dernier jour du mois à 18 h.
    static func recaps(now: Date = Date(), calendar: Calendar = Calendar.current) async {
        var list: [ModuleReminder] = []
        for step in 0...1 {
            let month: DateInterval = FactPeriods.month(now, calendar: calendar, offset: step)
            if let last = calendar.date(byAdding: .day, value: -1, to: month.end),
               let date = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: last) {
                list.append(ModuleReminder(key: "month\(step)", date: date, title: "Ton bilan du mois",
                                           body: "Le mois se termine, viens voir ce que ça donne."))
            }
        }
        await ModuleReminderScheduler.replace(moduleID: "recaps", with: list, now: now, calendar: calendar)
    }

    /// Trois jours avant chaque férié, à midi.
    static func holidays(now: Date = Date(), calendar: Calendar = Calendar.current) async {
        let year: Int = calendar.component(.year, from: now)
        let all: [BLHoliday] = BilansStats.holidays(year: year, calendar: calendar) + BilansStats.holidays(year: year + 1, calendar: calendar)
        let list: [ModuleReminder] = all.compactMap { (h: BLHoliday) -> ModuleReminder? in
            guard let eve = calendar.date(byAdding: .day, value: -3, to: h.date),
                  let date = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: eve) else { return nil }
            return ModuleReminder(key: "\(Int(h.date.timeIntervalSince1970))", date: date, title: "Férié bientôt : \(h.name)",
                                  body: "Vérifie ton planning.")
        }
        await ModuleReminderScheduler.replace(moduleID: "holiday_outlook", with: list, now: now, calendar: calendar)
    }
}
