import Foundation

/// Les rappels tranquilles ne sonnent pas en rafale : un seul à la fois, deux par jour. Les autres arrivent en silence. Pur.
enum CalmReminders {
    struct Item: Equatable {
        let id: String
        /// Identifiant de la fonction.
        let type: String
        let date: Date
    }

    /// Rien à faire dans la minute : ces rappels se lisent aussi bien sans avoir sonné.
    static let types: Set<String> = ["recaps", "weekend_preview", "holiday_outlook", "parcoursup", "job_hunt", "big_day", "homework", "vacation_prep", "driving_licence"]
    static let gap: TimeInterval = 30 * 60
    static let perDay: Int = 2

    static func toHush(_ items: [Item], calendar: Calendar) -> [String] {
        // À la même minute, celui qui presse sonne.
        let sorted: [Item] = items.sorted { (a: Item, b: Item) -> Bool in
            if a.date != b.date { return a.date < b.date }
            let calmA: Bool = types.contains(a.type)
            return calmA == types.contains(b.type) ? a.id < b.id : !calmA
        }
        var lastRing: Date? = nil
        var rung: [Date: Int] = [:]
        var hushed: [String] = []
        for item in sorted {
            if !types.contains(item.type) {
                lastRing = item.date
                continue
            }
            let day: Date = calendar.startOfDay(for: item.date)
            let isClose: Bool = lastRing.map { item.date.timeIntervalSince($0) < gap } ?? false
            if isClose || rung[day, default: 0] >= perDay {
                hushed.append(item.id)
            } else {
                rung[day, default: 0] += 1
                lastRing = item.date
            }
        }
        return hushed
    }
}
