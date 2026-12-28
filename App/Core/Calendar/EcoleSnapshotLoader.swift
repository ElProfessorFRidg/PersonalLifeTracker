import Foundation

/// Réunit les données locales des modules École pour la logique pure.
enum EcoleSnapshotLoader {
    static let budgetKey: String = "plt.exam_budget.settings"
    static let decidedKey: String = "plt.class_work_tradeoff.decided"

    static func budgetSettings(_ defaults: UserDefaults = UserDefaults.standard) -> ExamBudgetSettings {
        guard let data = defaults.data(forKey: budgetKey),
              let value = try? JSONRepair.read(ExamBudgetSettings.self, from: data, defaultValue: ExamBudgetSettings()) else { return ExamBudgetSettings() }
        return value
    }

    static func saveBudget(_ value: ExamBudgetSettings, defaults: UserDefaults = UserDefaults.standard) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: budgetKey) }
    }

    static func load() -> EcoleSnapshot {
        var s: EcoleSnapshot = EcoleSnapshot()
        let exams: ExamModeStore = ExamModeStore()
        let school: SchoolCalendarStore = SchoolCalendarStore()
        s.examPeriod = exams.period()
        s.examSkippedDay = exams.skippedDay
        s.breaks = school.allBreaks()
        s.zone = school.zone
        s.timetable = SchoolTimetableStore.shared.timetable
        s.nightThresholdMinutes = ShortNightSettings().thresholdMinutes
        s.breakMode = BreakSettingsStore.shared.mode
        s.breakReminderHours = BreakSettingsStore.shared.reminderHours
        for r in BreakStore.shared.records {
            s.breaksBySession[r.sessionUID, default: []].append(r.interval)
        }
        s.travel = TravelSettingsStore.shared.settings
        s.budget = budgetSettings()
        s.decidedConflicts = Set(UserDefaults.standard.stringArray(forKey: decidedKey) ?? [])
        return s
    }
}
