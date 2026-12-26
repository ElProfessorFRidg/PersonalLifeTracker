import Foundation

/// Une journée de 6 h à minuit, avec ce qui la prend. Tout le reste est à toi.
struct DaySky: Identifiable, Equatable {
    struct Block: Equatable {
        /// De 0 (6 h) à 1 (minuit).
        let range: ClosedRange<Double>
        let activity: ActivityType
        let start: String
    }

    let id: Date
    /// « Samedi »
    let name: String
    let blocks: [Block]
    /// L'heure qu'il est. Nil : un autre jour, ou la nuit.
    let now: Double?

    static let opening: Int = 6

    static func days(_ list: [Date], shifts: [ShiftFact], now: Date, calendar: Calendar) -> [DaySky] {
        return list.compactMap { (day: Date) -> DaySky? in
            let start: Date = calendar.startOfDay(for: day)
            guard let from = calendar.date(bySettingHour: opening, minute: 0, second: 0, of: start),
                  let to = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
            let length: Double = to.timeIntervalSince(from)
            let blocks: [Block] = shifts.filter { $0.start < to && $0.end > from }.sorted { $0.start < $1.start }.map { (shift: ShiftFact) -> Block in
                let low: Double = max(0, shift.start.timeIntervalSince(from) / length)
                let high: Double = min(1, shift.end.timeIntervalSince(from) / length)
                return Block(range: low...max(low, high), activity: shift.activity, start: shift.start >= start ? Formatting.clock(shift.start, calendar: calendar) : "")
            }
            let hour: Double = now.timeIntervalSince(from) / length
            let name: String = BilansStats.weekdayNames[BilansStats.weekdayIndex(day, calendar: calendar) - 1].capitalized
            return DaySky(id: start, name: name, blocks: blocks, now: (0...1).contains(hour) ? hour : nil)
        }
    }
}
