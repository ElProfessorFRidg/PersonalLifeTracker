import Foundation

/// Le mois sur lequel la paie et le relevé s'ouvrent. Le 1er, celui qui vient de finir : c'est lui qui va être payé. Pur.
enum OpeningMonth {
    static func start(workStarts: [Date], now: Date, calendar: Calendar) -> Date {
        let current: DateInterval = FactPeriods.month(now, calendar: calendar)
        let last: DateInterval = FactPeriods.month(now, calendar: calendar, offset: -1)
        let isStarted: Bool = workStarts.contains { $0 >= current.start && $0 < current.end }
        let hadWork: Bool = workStarts.contains { $0 >= last.start && $0 < last.end }
        return !isStarted && hadWork ? last.start : current.start
    }
}
