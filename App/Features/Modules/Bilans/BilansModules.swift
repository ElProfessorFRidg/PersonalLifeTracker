import SwiftUI

/// Bilans : point d'entrée unique des modules de ce groupe.
enum BilansModules: ModuleGroup {
    static let ids: [String] = [
        "recaps",
        "regularity",
        "heatmap",
        "self_compare",
        "weekend_preview",
        "weekly_balance",
        "return_recap",
        "holiday_outlook",
        "day_replay",
        "search",
        "place_memos"
    ]

    /// Écran d'un module, nil tant qu'il n'est pas construit.
    @MainActor
    static func screen(for id: String) -> AnyView? {
        switch id {
        case "recaps": return AnyView(BLRecapsView())
        case "regularity": return AnyView(BLRegularityView())
        case "heatmap": return AnyView(BLHeatmapView())
        case "self_compare": return AnyView(BLSelfCompareView())
        case "weekend_preview": return AnyView(BLWeekendView())
        case "weekly_balance": return AnyView(BLBalanceView())
        case "return_recap": return AnyView(BLReturnView())
        case "holiday_outlook": return AnyView(BLHolidayView())
        case "day_replay": return AnyView(BLReplayView())
        case "search": return AnyView(BLSearchView())
        case "place_memos": return AnyView(BLMemosView())
        default: return nil
        }
    }

    static func nudges(facts: AppFacts, active: Set<String>, now: Date, calendar: Calendar) -> [ModuleNudge] {
        var result: [ModuleNudge] = []
        if active.contains("return_recap") {
            let stored: Int = UserDefaults.standard.integer(forKey: "plt.return_recap.days")
            let days: Int = stored == 0 ? 7 : stored
            if let a = BilansStats.absence(facts: facts, minimumDays: days, now: now, calendar: calendar),
               UserDefaults.standard.double(forKey: "plt.return_recap.read") != a.end.timeIntervalSince1970 {
                result.append(ModuleNudge(id: "return_recap-\(Int(a.end.timeIntervalSince1970))", moduleID: "return_recap", priority: 70,
                                          symbol: "airplane.arrival", title: "De retour ?", message: "Le point sur ce qui t'attend."))
            }
        }
        if active.contains("holiday_outlook") {
            let year: Int = calendar.component(.year, from: now)
            let today: Date = calendar.startOfDay(for: now)
            let soon: Date = calendar.date(byAdding: .day, value: 7, to: today) ?? today
            let all: [BLHoliday] = BilansStats.holidays(year: year, calendar: calendar) + BilansStats.holidays(year: year + 1, calendar: calendar)
            if let h = all.first(where: { $0.date >= today && $0.date <= soon }) {
                result.append(ModuleNudge(id: "holiday_outlook-\(Int(h.date.timeIntervalSince1970))", moduleID: "holiday_outlook", priority: 40,
                                          symbol: "flag", title: "Férié : \(h.name)", message: Formatting.dayTitle(h.date, calendar: calendar)))
            }
        }
        if active.contains("place_memos"), let running = facts.running, running.placeID != nil {
            let memos: [BLMemo] = JSONFileStore<[BLMemo]>(fileName: "module_place_memos.json").load(defaultValue: [])
            if !BilansMemos.live(memos, placeID: running.placeID, now: now, calendar: calendar).isEmpty {
                result.append(ModuleNudge(id: "place_memos-\(running.id.uuidString)", moduleID: "place_memos", priority: 100,
                                          symbol: "note.text", title: "Tu as un mémo pour ce lieu", message: "Touche pour le lire."))
            }
        }
        if active.contains("recaps"), calendar.component(.day, from: now) <= 3 {
            let last: DateInterval = FactPeriods.month(now, calendar: calendar, offset: -1)
            if BilansStats.tracked(facts, in: last).count >= 3 {
                result.append(ModuleNudge(id: "recaps-\(Int(last.start.timeIntervalSince1970))", moduleID: "recaps", priority: 10,
                                          symbol: "sparkles", title: "Ton bilan du mois est prêt", message: "Un coup d'oeil sur le mois passé."))
            }
        }
        return result
    }
}
