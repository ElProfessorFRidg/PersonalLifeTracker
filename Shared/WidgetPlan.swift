import Foundation

/// Sept jours de planning à partir d'aujourd'hui, prêts à dessiner. Pur.
struct WidgetPlan: Equatable {
    struct Block: Equatable {
        /// En heures depuis minuit.
        let from: Double
        let to: Double
        let activity: ActivityType
    }

    struct Day: Equatable {
        let letter: String
        let number: Int
        let blocks: [Block]
    }

    static let dayCount: Int = 7
    /// Pour l'ouverture depuis le widget : pas une fonction, l'onglet Planning.
    static let link: String = "planning"

    let days: [Day]
    /// Heures affichées, de haut en bas.
    let from: Double
    let to: Double
    let workMinutes: Int
    let studyMinutes: Int

    static func make(_ slots: [WidgetSnapshot.Slot], now: Date, calendar: Calendar) -> WidgetPlan {
        let letters: [String] = ["D", "L", "M", "M", "J", "V", "S"]
        let today: Date = calendar.startOfDay(for: now)
        let starts: [Date] = (0...dayCount).map { calendar.date(byAdding: .day, value: $0, to: today) ?? today }
        let days: [Day] = (0..<dayCount).map { (index: Int) -> Day in
            let start: Date = starts[index]
            let end: Date = starts[index + 1]
            // Une nuit de taf se coupe à minuit : un bout dans chaque colonne.
            let blocks: [Block] = slots.filter { $0.start < end && $0.end > start }.map { (slot: WidgetSnapshot.Slot) -> Block in
                Block(from: slot.start <= start ? 0 : hour(slot.start, calendar: calendar), to: slot.end >= end ? 24 : hour(slot.end, calendar: calendar), activity: slot.activity)
            }.filter { $0.to > $0.from }
            return Day(letter: letters[max(0, min(6, calendar.component(.weekday, from: start) - 1))], number: calendar.component(.day, from: start), blocks: blocks)
        }
        let all: [Block] = days.flatMap { $0.blocks }
        var low: Double = floor(all.map { $0.from }.min() ?? 8)
        var high: Double = ceil(all.map { $0.to }.max() ?? 20)
        // Un seul petit créneau ne remplit pas toute la hauteur.
        if high - low < 8 {
            low = max(0, min(low, high - 8))
            high = min(24, low + 8)
            low = high - 8
        }
        func minutes(_ activity: ActivityType) -> Int {
            return slots.filter { $0.activity == activity && $0.start >= today && $0.start < starts[dayCount] }
                .reduce(0) { $0 + Int($1.end.timeIntervalSince($1.start)) / 60 }
        }
        return WidgetPlan(days: days, from: low, to: high, workMinutes: minutes(.work), studyMinutes: minutes(.education))
    }

    private static func hour(_ date: Date, calendar: Calendar) -> Double {
        let c: DateComponents = calendar.dateComponents([.hour, .minute], from: date)
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
    }
}
