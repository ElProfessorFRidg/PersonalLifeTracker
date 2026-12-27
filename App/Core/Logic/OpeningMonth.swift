import Foundation

/// Le mois sur lequel la paie et le relevé s'ouvrent. Le 1er, celui qui vient de finir : c'est lui qui va être payé. Pur.
enum OpeningMonth {
    /// Avec une paie du 21 au 20, le mois est celui où la période se clôture.
    static func start(workStarts: [Date], closingDay: Int = 0, now: Date, calendar: Calendar) -> Date {
        let current: DateInterval = ArgentPeriod.interval(containing: now, closingDay: closingDay, calendar: calendar)
        let last: DateInterval = ArgentPeriod.interval(containing: now, closingDay: closingDay, offset: -1, calendar: calendar)
        let isStarted: Bool = workStarts.contains { $0 >= current.start && $0 < current.end }
        let hadWork: Bool = workStarts.contains { $0 >= last.start && $0 < last.end }
        return ArgentPeriod.closingMonth(of: !isStarted && hadWork ? last : current, calendar: calendar)
    }
}
