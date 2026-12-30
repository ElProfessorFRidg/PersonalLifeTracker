import SwiftUI

/// Bilans : point d'entrée unique des modules de ce groupe.
enum BilansModules: ModuleGroup {
    static let ids: [String] = [
        "recaps",
        "share_summary",
        "regularity",
        "self_compare",
        "trophees",
        "resolutions",
        "weekend_preview",
        "weekly_balance",
        "heatmap",
        "constraint_counters",
        "return_recap",
        "holiday_outlook",
        "day_replay",
        "place_memos"
    ]

    /// Écran d'un module, nil tant qu'il n'est pas construit.
    @MainActor
    static func screen(for id: String) -> AnyView? {
        switch id {
        case "recaps", "heatmap", "constraint_counters": return AnyView(StatsView(isRoot: false, opening: .year))
        case "weekly_balance": return AnyView(StatsView(isRoot: false))
        case "share_summary": return AnyView(BLShareHoursView())
        case "regularity": return AnyView(BLRegularityView())
        case "self_compare": return AnyView(BLSelfCompareView())
        case "trophees": return AnyView(BLTropheesView())
        case "resolutions": return AnyView(ResolutionsView())
        case "weekend_preview": return AnyView(PlanningJourView(day: BilansStats.nextRestDay(raw: UserDefaults.standard.string(forKey: "plt.weekend_preview.days") ?? "67", now: Date(), calendar: Calendar.current)))
        case "holiday_outlook": return AnyView(HolidaysView(page: .feasts))
        case "day_replay": return AnyView(BLReplayView())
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
                                          symbol: "airplane.arrival", title: "De retour ?", message: "Ce qui t'attend"))
            }
        }
        if active.contains("holiday_outlook") {
            let year: Int = calendar.component(.year, from: now)
            let today: Date = calendar.startOfDay(for: now)
            let soon: Date = calendar.date(byAdding: .day, value: 7, to: today) ?? today
            let all: [BLHoliday] = BilansStats.holidays(year: year, calendar: calendar) + BilansStats.holidays(year: year + 1, calendar: calendar)
            // Le jour même, l'Accueil et le planning le disent déjà : ici, seulement ce qui se prépare.
            if let h = all.first(where: { $0.date > today && $0.date <= soon }) {
                result.append(ModuleNudge(id: "holiday_outlook-\(Int(h.date.timeIntervalSince1970))", moduleID: "holiday_outlook", priority: 40,
                                          symbol: "flag", title: "Férié : \(h.name)", message: DonneesText.capitalized(Formatting.dayTitle(h.date, calendar: calendar))))
            }
        }
        if active.contains(Resolutions.moduleID), let found = Resolutions.nudge(ResolutionsData.load(), facts: facts, now: now, calendar: calendar) { result.append(found) }
        if active.contains("trophees"), let stored = UserDefaults.standard.string(forKey: Trophees.key), !stored.isEmpty {
            let new: [Trophee] = Trophees.fresh(Trophees.all(facts: facts, now: now, calendar: calendar), stored: stored)
            if let first = new.first {
                result.append(ModuleNudge(id: "trophees-\(new.map { "\($0.id)\($0.level)" }.joined(separator: "-"))", moduleID: "trophees", priority: 45,
                                          symbol: "trophy.fill", title: new.count > 1 ? "\(new.count) nouveaux trophées" : "Nouveau trophée", message: first.headline))
            }
        }
        if active.contains("place_memos"), let running = facts.running, running.placeID != nil {
            let memos: [BLMemo] = JSONFileStore<[BLMemo]>(fileName: "module_place_memos.json").load(defaultValue: [])
            if !BilansMemos.live(memos, placeID: running.placeID, now: now, calendar: calendar).isEmpty {
                result.append(ModuleNudge(id: "place_memos-\(running.id.uuidString)", moduleID: "place_memos", priority: 100,
                                          symbol: "note.text", title: "Tu as un mémo pour ce lieu", message: facts.place(running.placeID)?.name ?? "Tu y es"))
            }
        }
        return result
    }
}
