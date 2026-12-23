import SwiftUI

/// Au quotidien : point d'entrée unique des modules de ce groupe.
enum QuotidienModules: ModuleGroup {
    static let ids: [String] = [
        "now_card",
        "morning_brief",
        "smart_notifications",
        "day_assistant",
        "rough_day",
        "focus",
        "end_of_day_countdown",
        "departure_checklist",
        "badge_reminder",
        "going_home",
        "delay_log",
        "vacation_mode",
        "vacation_prep",
        "travel_calibration",
        "wake_alarm"
    ]

    /// Écran d'un module, nil tant qu'il n'est pas construit.
    @MainActor
    static func screen(for id: String) -> AnyView? {
        switch id {
        case "now_card": return AnyView(NowCardModuleView())
        case "morning_brief": return AnyView(MorningBriefView())
        case "smart_notifications": return AnyView(SmartNotificationsView())
        case "day_assistant": return AnyView(DayAssistantView())
        case "rough_day": return AnyView(RoughDayView())
        case "focus": return AnyView(FocusTimerView())
        case "end_of_day_countdown": return AnyView(EndOfDayCountdownView())
        case "departure_checklist": return AnyView(DepartureChecklistView())
        case "badge_reminder": return AnyView(BadgeReminderView())
        case "going_home": return AnyView(GoingHomeView())
        case "delay_log": return AnyView(DelayLogView())
        case "vacation_mode": return AnyView(VacationModeView())
        case "vacation_prep": return AnyView(VacationPrepView())
        case "travel_calibration": return AnyView(TravelCalibrationView())
        case "wake_alarm": return AnyView(WakeAlarmView())
        default: return nil
        }
    }

    static func nudges(facts: AppFacts, active: Set<String>, now: Date, calendar: Calendar) -> [ModuleNudge] {
        let pause: VacationPause? = active.contains("vacation_mode") ? VacationPauseStore().load() : nil
        if let pause = pause, pause.contains(now) {
            // En vacances : un seul message, le reste se tait.
            return [ModuleNudge(id: "vacation_mode-\(Int(pause.start.timeIntervalSince1970))", moduleID: "vacation_mode", priority: 80,
                                symbol: "airplane", title: "Mode vacances",
                                message: QuoVacationRules.stateText(pause, now: now, calendar: calendar))]
        }
        var result: [ModuleNudge] = []
        if active.contains("smart_notifications"), let nudge = notificationNudge(now: now) { result.append(nudge) }
        if active.contains("day_assistant"), let nudge = assistantNudge(facts: facts, now: now, calendar: calendar) { result.append(nudge) }
        if active.contains("departure_checklist") {
            let list: QuoChecklist = QuoStores.checklist.load(defaultValue: QuoChecklist())
            if let nudge = checklistNudge(list: list, facts: facts, now: now, calendar: calendar) { result.append(nudge) }
        }
        if active.contains("vacation_prep") {
            let data: QuoPrepData = QuoStores.prep.load(defaultValue: QuoPrepData())
            if let nudge = prepNudge(data: data, active: active, now: now, calendar: calendar) { result.append(nudge) }
        }
        return result
    }

    private static func notificationNudge(now: Date) -> ModuleNudge? {
        guard let type = NotificationHistoryStore().proposal(now: now) else { return nil }
        let month: Int = Int(now.timeIntervalSince1970 / NotificationLearning.proposalPause)
        return ModuleNudge(id: "smart_notifications-\(type)-\(month)", moduleID: "smart_notifications", priority: 40, symbol: "bell.slash",
                           title: "Tu ne réagis plus à ces rappels", message: "\(QuoNotificationTypes.title(type)) : je les coupe ?")
    }

    /// Le soir seulement, et seulement si un truc sort de l'ordinaire.
    static func assistantNudge(facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        if facts.running != nil || calendar.component(.hour, from: now) < 18 { return nil }
        let defaults: UserDefaults = UserDefaults.standard
        let threshold: Int = (defaults.object(forKey: DayAssistantView.thresholdKey) as? Int) ?? 30
        let accepted: Set<String> = DayAssistantView.accepted(defaults.string(forKey: DayAssistantView.normalKey) ?? "")
        let odd: [QuoDayFact] = QuoDayStory.unusual(day: now, facts: facts.withTrackedClassDay(now, calendar: calendar), thresholdMinutes: threshold, now: now, calendar: calendar)
            .filter { !accepted.contains($0.id) }
        guard let first = odd.first else { return nil }
        let more: String = odd.count > 1 ? " Et \(odd.count - 1) autre\(odd.count > 2 ? "s" : "")." : ""
        return ModuleNudge(id: "day_assistant-\(QuoText.dayKey(now, calendar: calendar))", moduleID: "day_assistant", priority: 45,
                           symbol: "text.magnifyingglass", title: first.title, message: first.reason + more)
    }

    static func checklistNudge(list: QuoChecklist, facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard let shift = facts.nextShift(after: now), facts.running == nil,
              shift.start.timeIntervalSince(now) <= Double(list.leadMinutes) * 60 else { return nil }
        let day: String = QuoText.dayKey(shift.start, calendar: calendar)
        if list.items(for: shift.activity).isEmpty || list.isComplete(shift.activity, day: day) { return nil }
        return ModuleNudge(id: "departure_checklist-\(shift.id.uuidString)", moduleID: "departure_checklist", priority: 70, symbol: "checklist",
                           title: "Check rapide avant de partir ?", message: list.items(for: shift.activity).joined(separator: ", "))
    }

    static func prepNudge(data: QuoPrepData, active: Set<String>, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard let departure = data.departure else { return nil }
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: departure)).day ?? -1
        let left: Int = QuoPrepRules.remaining(data, active: active)
        if days < 0 || days > 7 || left == 0 { return nil }
        let when: String = days == 0 ? "aujourd'hui" : (days == 1 ? "demain" : "dans \(days) jours")
        return ModuleNudge(id: "vacation_prep-\(QuoText.dayKey(departure, calendar: calendar))", moduleID: "vacation_prep", priority: 60,
                           symbol: "suitcase.fill", title: "Tu pars \(when)",
                           message: "\(DonneesText.plural(left, "étape", "étapes")) à préparer")
    }
}
