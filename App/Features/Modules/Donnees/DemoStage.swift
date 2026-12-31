import Foundation
import SwiftData

/// Décor du mode démo : une base fictive en mémoire et une liste de fonctions qui ne lisent que cette base.
@MainActor
struct DemoStage {
    let container: ModelContainer
    let modules: ModuleStore

    /// Fonctions gardées : celles qui lisent la base. Les autres (notes, pauses, arrêts repérés, sauvegarde...) montreraient tes vraies données.
    static let allowed: [String] = ["core", "employment", "pay", "contract_hours", "leave", "weekly_review", "missing_hours",
                                    "share_summary", "ask_assistant", "data_trust", "glossary", "proof_pack"]

    private static var cached: DemoStage? = nil

    /// Recréé à chaque entrée dans le mode démo. Nil si la base fictive n'a pas pu s'ouvrir.
    static func current() -> DemoStage? {
        return cached
    }

    static func enter(now: Date = Date(), calendar: Calendar = Calendar.current) -> Bool {
        guard let container = try? AppModelContainer.make(inMemory: true),
              let defaults = UserDefaults(suiteName: "plt.demo") else { return false }
        defaults.set(allowed, forKey: ModuleStore.defaultsKey)
        defaults.set(ModuleRegistry.all.map { $0.id }, forKey: ModuleStore.seenKey)
        do {
            try fill(container.mainContext, now: now, calendar: calendar)
        } catch {
            return false
        }
        cached = DemoStage(container: container, modules: ModuleStore(defaults: defaults))
        DemoMode.shared.isOn = true
        return true
    }

    /// Un job de caisse à 12 h par semaine et des cours, sur six semaines. Tout est inventé.
    static func fill(_ context: ModelContext, now: Date, calendar: Calendar) throws {
        let shop: Place = Place(name: "Épicerie Démo", type: .taf, latitude: 48.8566, longitude: 2.3522, address: "1 rue de l'Exemple")
        let school: Place = Place(name: "Campus Démo", type: .cours, latitude: 48.8466, longitude: 2.3446, radius: 150, address: "2 rue de l'Exemple")
        context.insert(shop)
        context.insert(school)
        let today: Date = calendar.startOfDay(for: now)
        let employer: Employer = Employer(name: "Épicerie Démo")
        context.insert(employer)
        let start: Date = calendar.date(byAdding: .month, value: -3, to: today) ?? today
        let contract: Contract = Contract(kind: .cdi, startDate: start, endDate: nil, weeklyHours: 12, employer: nil)
        contract.hourlyGrossRate = 12.8
        contract.placeUIDs = [shop.uid]
        context.insert(contract)
        contract.employer = employer

        func at(_ day: Date, _ hour: Int, _ minute: Int) -> Date {
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        // Six semaines entières avant celle-ci : une première semaine coupée donnerait des heures « en moins ».
        let first: Int = -42 - BilansStats.weekdayIndex(today, calendar: calendar) + 1
        for offset in first...13 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let weekday: Int = calendar.component(.weekday, from: day)
            let works: Bool = weekday == 4 || weekday == 6 || weekday == 7
            let studies: Bool = weekday == 2 || weekday == 3 || weekday == 5
            if works {
                context.insert(PlannedShift(start: at(day, 17, 0), end: at(day, 21, 0), activity: .work, placeUID: shop.uid, employerUID: employer.uid))
                if offset < 0 {
                    let session: WorkSession = WorkSession(activity: .work, start: at(day, 16, 57), end: at(day, 21, 4), place: nil,
                                                           source: .gps, isConfirmed: offset < -2)
                    context.insert(session)
                    session.place = shop
                }
            }
            if studies && offset < 0 {
                let session: WorkSession = WorkSession(activity: .education, start: at(day, 8, 58), end: at(day, 12, 3), place: nil, source: .gps)
                context.insert(session)
                session.place = school
            }
        }
        try context.save()
    }
}
