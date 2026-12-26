import Foundation

/// Le mois en ville. Pur, Foundation seulement.
enum CityMonth {
    static let lateHour: Int = 20

    static func blocks(facts: AppFacts, month: DateInterval, now: Date, calendar: Calendar) -> [CityBlock] {
        let days: [Date] = FactPeriods.days(in: month, calendar: calendar)
        guard let first = days.first else { return [] }
        let leading: Int = BilansStats.weekdayIndex(first, calendar: calendar) - 1
        let cells: [Date: BLCell] = BilansStats.cells(facts: facts, in: month, now: now, calendar: calendar)
        let today: Date = calendar.startOfDay(for: now)
        var result: [CityBlock] = days.enumerated().map { (index: Int, day: Date) -> CityBlock in
            var block: CityBlock = CityBlock(day: day, number: index + 1, column: (leading + index) % 7, row: (leading + index) / 7)
            let cell: BLCell = cells[day] ?? BLCell()
            block.work = cell.work
            block.study = cell.study
            block.isDoubtful = cell.doubt
            block.isToday = day == today
            if facts.leaves.contains(where: { $0.startDay <= day && $0.endDay >= day }) {
                block.ground = .leave
            } else if day < today {
                block.ground = .tree
            }
            return block
        }
        func index(of date: Date) -> Int? {
            let day: Date = calendar.startOfDay(for: date)
            return result.firstIndex { $0.day == day }
        }
        for s in BilansStats.tracked(facts, in: month) {
            guard let i = index(of: s.start) else { continue }
            if s.end == nil { result[i].isRunning = true }
            let end: Date = s.end ?? now
            if !calendar.isDate(end, inSameDayAs: s.start) || calendar.component(.hour, from: end) >= lateHour { result[i].isLate = true }
        }
        for shift in facts.shifts where shift.end > now && shift.start < month.end && shift.start >= month.start {
            guard let i = index(of: shift.start), result[i].ground != .leave else { continue }
            result[i].planned += shift.minutesLeft(now)
        }
        return result
    }

    /// Les douze quartiers d'une année.
    static func districts(facts: AppFacts, year: DateInterval, now: Date, calendar: Calendar) -> [CityDistrict] {
        return (0..<12).map { (index: Int) -> CityDistrict in
            let month: DateInterval = FactPeriods.month(year.start, calendar: calendar, offset: index)
            return CityDistrict(month: month.start, blocks: blocks(facts: facts, month: month, now: now, calendar: calendar))
        }
    }
}

/// Un mois dans la ville de l'année.
struct CityDistrict: Equatable, Identifiable {
    let month: Date
    let blocks: [CityBlock]

    var id: Date { return month }
    var work: Int { return blocks.reduce(0) { $0 + $1.work } }
    var study: Int { return blocks.reduce(0) { $0 + $1.study } }
}
