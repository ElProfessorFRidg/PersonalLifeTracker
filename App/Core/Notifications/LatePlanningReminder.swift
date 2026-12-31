import Foundation

/// « Le planning de la semaine prochaine est pas encore là » : au jour et à l'heure où tu le reçois d'habitude, s'il manque.
enum LatePlanningReminderStore {
    static let moduleID: String = "planning_ocr"
    static let onKey: String = "plt.late_planning.on"
    static let weekdayKey: String = "plt.late_planning.weekday"
    static let minutesKey: String = "plt.late_planning.minutes"
    private static let importsKey: String = "plt.late_planning.imports"

    static var importDates: [Date] {
        let raw: [Double] = UserDefaults.standard.array(forKey: importsKey) as? [Double] ?? []
        return raw.map { Date(timeIntervalSince1970: $0) }
    }

    /// Un planning d'une semaine à venir vient d'être gardé. Plusieurs photos de suite comptent pour une fois.
    static func noteImport(now: Date = Date(), calendar: Calendar = Calendar.current) {
        let kept: [Date] = importDates.filter { !calendar.isDate($0, inSameDayAs: now) } + [now]
        UserDefaults.standard.set(kept.suffix(8).map { $0.timeIntervalSince1970 }, forKey: importsKey)
    }

    static func slot(now: Date = Date(), calendar: Calendar = Calendar.current, defaults: UserDefaults = UserDefaults.standard) -> LatePlanningSlot {
        if let weekday = defaults.object(forKey: weekdayKey) as? Int, let minutes = defaults.object(forKey: minutesKey) as? Int {
            return LatePlanningSlot(weekday: weekday, minutes: minutes)
        }
        return LatePlanningRules.proposedSlot(importDates: importDates, now: now, calendar: calendar)
    }

    static func sync(facts: AppFacts, now: Date = Date(), calendar: Calendar = Calendar.current) async {
        let isOn: Bool = UserDefaults.standard.bool(forKey: onKey) && ModuleFlag.isEnabled(moduleID) && (facts.lastDay().map { $0 >= calendar.startOfDay(for: now) } ?? true)
        let exams: ExamPeriod? = EcoleSnapshotLoader.load().examPeriod
        let dates: [LatePlanningDeadline] = !isOn ? [] : LatePlanningRules
            .deadlines(slot: slot(now: now, calendar: calendar), shifts: facts.shifts, leaves: facts.leaves, now: now, calendar: calendar)
            .filter { (d: LatePlanningDeadline) -> Bool in
                // Ton contrat s'arrête avant cette semaine-là : personne ne t'enverra de planning.
                if !facts.isHired(on: d.week, now: now, calendar: calendar) { return false }
                guard let period = exams else { return true }
                return d.date < calendar.startOfDay(for: period.startDay) || d.date >= calendar.startOfDay(for: period.endDay).addingTimeInterval(86_400)
            }
        let list: [ModuleReminder] = dates.map {
            ModuleReminder(key: "late-\(Int($0.week.timeIntervalSince1970))", date: $0.date, title: LatePlanningRules.reminderTitle, body: LatePlanningRules.reminderMessage)
        }
        await ModuleReminderScheduler.replace(moduleID: moduleID, with: list, now: now, calendar: calendar)
    }
}
