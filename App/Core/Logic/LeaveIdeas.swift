import Foundation

/// Le bon moment pour poser : peu de jours comptés, beaucoup de jours sans taf. Pur.
struct LeaveIdea: Equatable, Identifiable {
    enum Day: Equatable {
        case work, off
        /// Retiré du solde. Il y en a autant que `cost`, fériés comptés compris.
        case leave
        /// Un jour de taf sauté qui ne coûte rien : un dimanche, par exemple.
        case spared
        case holiday(isCounted: Bool)

        var isCounted: Bool { return self == .leave || self == .holiday(isCounted: true) }
    }

    /// Premier jour posé, et veille du retour au taf.
    let start: Date
    let end: Date
    let restStart: Date
    let restDays: Int
    /// Jours retirés du solde, comptés comme dans la feuille de congé.
    let cost: Int
    /// Tout le repos, avec un jour de taf avant et après.
    let days: [Day]

    var id: Date { return start }
}

enum LeaveIdeas {
    static let horizonDays: Int = 150
    /// Un congé se demande à l'avance.
    static let noticeDays: Int = 14
    static let longest: Int = 12
    /// Quelques jours, une semaine, deux semaines : une idée de chaque.
    private static let sizes: [(cost: ClosedRange<Int>, rest: Int)] = [(1...3, 4), (4...6, 7), (7...12, 14)]

    /// Jours de la semaine travaillés au moins une semaine sur deux, sur les huit dernières. 1 = dimanche.
    static func usualWeekdays(facts: AppFacts, now: Date, calendar: Calendar) -> Set<Int> {
        let from: Date = calendar.date(byAdding: .day, value: -56, to: now) ?? now
        let starts: [Date] = facts.shifts.filter { $0.activity == .work }.map { $0.start } + facts.sessions.filter { $0.activity == .work }.map { $0.start }
        let days: Set<Date> = Set(starts.filter { $0 >= from && $0 <= now }.map { calendar.startOfDay(for: $0) })
        let weeks: Int = Set(days.map { PlanningRules.weekStart(for: $0, calendar: calendar) }).count
        if weeks < 2 { return [] }
        var count: [Int: Int] = [:]
        for day in days { count[calendar.component(.weekday, from: day), default: 0] += 1 }
        return Set(count.filter { $0.value * 2 >= weeks }.map { $0.key })
    }

    /// `planned` : tous les débuts de taf connus à venir, rythme des semaines compris. `isSchoolBreak` : à repos égal, les vacances d'abord.
    static func best(facts: AppFacts, planned: [Date], remaining: Double, unit: LeaveUnit, isSchoolBreak: ((Date) -> Bool)?, now: Date,
                     calendar: Calendar) -> [LeaveIdea] {
        if remaining < 1 { return [] }
        let usual: Set<Int> = usualWeekdays(facts: facts, now: now, calendar: calendar)
        let works: Set<Date> = Set(planned.map { calendar.startOfDay(for: $0) })
        let knownWeeks: Set<Date> = Set(works.map { PlanningRules.weekStart(for: $0, calendar: calendar) })
        // Un férié déjà travaillé : les prochains le seront sans doute aussi. Le 1er mai jamais.
        let worksHolidays: Bool = facts.sessions.contains { $0.activity == .work && SchoolCalendarRules.isPublicHoliday($0.start, calendar: calendar) }
        let isClosed: Bool = ClosedHolidays.areOff(facts: facts, now: now, calendar: calendar)
        let today: Date = calendar.startOfDay(for: now)
        let list: [Date] = (0...horizonDays).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let holidays: [Bool] = list.map { SchoolCalendarRules.isPublicHoliday($0, calendar: calendar) }
        let costs: [Bool] = list.map { LeaveRules.isCounted($0, unit: unit, calendar: calendar) && !LeaveRules.isSpared($0, skipsHolidays: isClosed, calendar: calendar) }
        let isWork: [Bool] = list.enumerated().map { (item: (offset: Int, element: Date)) -> Bool in
            if works.contains(item.element) { return true }
            if knownWeeks.contains(PlanningRules.weekStart(for: item.element, calendar: calendar)) { return false }
            let isMayFirst: Bool = calendar.component(.month, from: item.element) == 5 && calendar.component(.day, from: item.element) == 1
            if holidays[item.offset] && (!worksHolidays || isMayFirst) { return false }
            return usual.contains(calendar.component(.weekday, from: item.element)) && facts.isHired(on: item.element, now: now, calendar: calendar)
        }
        let away: [Bool] = list.map { (day: Date) -> Bool in facts.leaves.contains { day >= calendar.startOfDay(for: $0.startDay) && day <= $0.endDay } }
        let working: [Int] = list.indices.filter { isWork[$0] }
        let limit: Int = min(longest, Int(remaining))

        var found: [(idea: LeaveIdea, score: Double)] = []
        for first in working.indices where working[first] >= noticeDays && first > 0 {
            for last in first..<(working.count - 1) {
                let start: Int = working[first]
                let before: Int = working[first - 1]
                let after: Int = working[last + 1]
                let cost: Int = costs[start..<after].filter { $0 }.count
                if cost > limit { break }
                // Collé à un autre congé, le compte ne serait plus le bon.
                if cost < 1 || away[before...after].contains(true) { continue }
                let rest: Int = after - before - 1
                if rest < cost + 2 || rest < 4 { continue }
                let days: [LeaveIdea.Day] = (before...after).map { (index: Int) -> LeaveIdea.Day in
                    if index == before || index == after { return .work }
                    let isCounted: Bool = index >= start && costs[index]
                    if holidays[index] && !isWork[index] { return .holiday(isCounted: isCounted) }
                    if isCounted { return .leave }
                    return isWork[index] ? .spared : .off
                }
                let freed: Int = isSchoolBreak.map { (test: (Date) -> Bool) -> Int in list[(before + 1)..<after].filter { test($0) }.count } ?? 0
                let score: Double = Double(rest) / Double(cost) * (1 + 0.5 * Double(freed) / Double(rest))
                // Un férié fermé à la fin ne se pose pas.
                var end: Int = after - 1
                while end > start && holidays[end] && !costs[end] { end -= 1 }
                found.append((LeaveIdea(start: list[start], end: list[end], restStart: list[before + 1], restDays: rest, cost: cost, days: days), score))
            }
        }
        var chosen: [LeaveIdea] = []
        for size in sizes {
            // Trois dates différentes, pas trois durées de la même.
            let free: [(idea: LeaveIdea, score: Double)] = found.filter { (item: (idea: LeaveIdea, score: Double)) -> Bool in
                size.cost.contains(item.idea.cost) && item.idea.restDays >= size.rest
                    && !chosen.contains { $0.restStart <= item.idea.end && $0.end >= item.idea.restStart }
            }
            let top: (idea: LeaveIdea, score: Double)? = free.max { $0.score != $1.score ? $0.score < $1.score : $0.idea.start > $1.idea.start }
            if let idea = top?.idea { chosen.append(idea) }
        }
        return chosen.sorted { $0.start < $1.start }
    }
}
