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
        "wake_alarm",
        "big_day",
        "shopping_list",
        "driving_licence",
        "appointments",
        "todos",
        "wallet_cards"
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
        case "big_day": return AnyView(BigDayView())
        case "shopping_list": return AnyView(GroceriesView())
        case "wallet_cards": return AnyView(WalletCardsView())
        case "driving_licence": return AnyView(DrivingView())
        case "appointments": return AnyView(AppointmentsView())
        case "todos": return AnyView(TodosView())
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
        if active.contains("day_assistant"), let nudge = assistantNudge(facts: facts, now: now, calendar: calendar) { result.append(nudge) }
        if active.contains("departure_checklist") {
            let list: QuoChecklist = QuoStores.checklist.load(defaultValue: QuoChecklist())
            if let nudge = checklistNudge(list: list, facts: facts, now: now, calendar: calendar) { result.append(nudge) }
        }
        if active.contains("vacation_prep") {
            let data: QuoPrepData = QuoStores.prep.load(defaultValue: QuoPrepData())
            if let nudge = prepNudge(data: data, active: active, now: now, calendar: calendar) { result.append(nudge) }
        }
        if active.contains("big_day"), let nudge = BigDays.nudge(BigDaysData.load(), facts: facts, now: now, calendar: calendar) { result.append(nudge) }
        if active.contains(Appointments.moduleID), !Appointments.upcoming(facts.shifts, now: now).isEmpty,
           let nudge = Appointments.nudge(facts: facts.withClassDays(from: now, days: 15, calendar: calendar), now: now, calendar: calendar) { result.append(nudge) }
        if active.contains(Todos.moduleID), let nudge = Todos.nudge(TodosData.load(), now: now, calendar: calendar) { result.append(nudge) }
        if active.contains("driving_licence"), let nudge = drivingNudge(facts: facts, now: now, calendar: calendar) { result.append(nudge) }
        if active.contains("shopping_list"), let nudge = Groceries.nudge(GroceryData.load(), facts: facts, now: now, calendar: calendar) { result.append(nudge) }
        if active.contains(WalletCards.moduleID), let nudge = WalletCards.nudge(WalletCardsData.load(), facts: facts, now: now, calendar: calendar) { result.append(nudge) }
        return result
    }

    /// Sans leçon ni code noté, pas la peine de lire les cours.
    static func drivingNudge(facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        let data: DrivingData = DrivingData.load()
        if data.codeDay == nil && Driving.upcoming(data, now: now).isEmpty { return nil }
        return Driving.nudge(data, facts: facts.withClassDays(from: now, days: 14, calendar: calendar), now: now, calendar: calendar)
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
        guard let shift = facts.withoutLeaveShifts(calendar: calendar).nextShift(after: now), facts.running == nil,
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
