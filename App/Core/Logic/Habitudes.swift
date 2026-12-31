import Foundation

/// Combien de fois sur combien.
struct Part: Equatable {
    var count: Int = 0
    var total: Int = 0

    var percent: Int { return total == 0 ? 0 : Int((Double(count) * 100 / Double(total)).rounded()) }
    /// Le reste : « sans taf ». Toujours le complément du pourcentage écrit.
    var rest: Int { return total == 0 ? 0 : 100 - percent }

    mutating func add(_ isCounted: Bool) {
        total += 1
        if isCounted { count += 1 }
    }
}

/// Ce que tes horaires disent de toi, compté sur les sessions confirmées. Pur.
/// Un jour de congé ne compte ni pour ni contre. Un jour prévu mais jamais confirmé non plus : on ne sait pas ce qui s'est passé.
struct Habitudes {
    /// Trois mois : assez pour une habitude, assez court pour rester vrai.
    static let windowDays: Int = 91
    static let monthDays: Int = 28
    static let minimumDays: Int = 21
    static let minimumSessions: Int = 6
    /// Minutes depuis le début de la journée.
    static let eveningOut: Int = 20 * 60 + 30
    static let lateEnd: Int = 21 * 60

    enum Kind: Equatable {
        case taf, cours, both
        case rest
        /// Congé, ou prévu sans réponse.
        case unknown

        var hasWork: Bool { return self == .taf || self == .both }
    }

    struct Day {
        let date: Date
        /// 1 dimanche, 7 samedi, comme `Calendar`.
        let weekday: Int
        var kind: Kind
        /// Premier début et dernière fin du taf, en minutes depuis minuit. La fin dépasse 1 440 après minuit.
        var from: Int = 0
        var to: Int = 0
        var minutes: Int = 0
        var isEvening: Bool = false
        var isMidday: Bool = false
        var isSnack: Bool = false
        var studyFrom: Int? = nil
        /// Commencé le soir, fini au petit matin.
        var isNight: Bool { return kind.hasWork && from >= 18 * 60 && to >= 26 * 60 }
        /// Fini à 4 h ou plus tard le lendemain : ce lendemain-là n'est plus libre.
        var eatsNextDay: Bool { return kind.hasWork && to >= (24 + Habitudes.dawn) * 60 }
    }

    static let dawn: Int = 4

    /// Le jour où ça commence, et le lendemain quand la nuit va jusqu'à 4 h.
    static func days(from start: Date, to end: Date, calendar: Calendar) -> Set<Date> {
        let late: Date = calendar.date(byAdding: .hour, value: -dawn, to: end) ?? end
        return [calendar.startOfDay(for: start), calendar.startOfDay(for: max(start, late))]
    }

    let now: Date
    let calendar: Calendar
    /// Du plus ancien à hier.
    let days: [Day]
    let today: Day
    /// Du taf ou des cours prévus aujourd'hui, ou déjà faits.
    let hasWorkToday: Bool
    let hasAnythingToday: Bool
    let isLive: Bool
    let hasWorkTonight: Bool
    let firstToday: Int?
    /// Le planning sert vraiment : un jour vide veut dire libre, pas « pas rempli ».
    let isPlanned: Bool
    let lastPlanned: Date?
    /// Jours à venir qui ont quelque chose, sur deux semaines.
    let busyAhead: Set<Date>
    let workAhead: Set<Date>
    let monthMinutes: Int
    let monthStudyMinutes: Int
    let yearMinutes: Int
    let yearDays: Int
    let yearHolidays: Int
    /// Écart avec le mois d'avant à la même date. Nil s'il n'est pas suivi en entier.
    let monthDelta: Int?
    let hasSickLeave: Bool
    /// Des cours avant 10 h ces jours-ci : pas de grasse mat, même si le taf commence l'après-midi.
    let hasMorningClasses: Bool

    /// Nil tant qu'il n'y a pas trois semaines suivies et six sessions de taf : une habitude ne s'invente pas.
    init?(facts: AppFacts, now: Date, calendar: Calendar) {
        let today: Date = calendar.startOfDay(for: now)
        let all: [SessionFact] = facts.sessions.filter { $0.isConfirmed && $0.end != nil && ($0.activity == .work || $0.activity == .education) }
        guard let first = all.first?.start, let oldest = calendar.date(byAdding: .day, value: -Habitudes.windowDays, to: today) else { return nil }
        let start: Date = max(calendar.startOfDay(for: first), oldest)
        let list: [Day] = Habitudes.days(facts: facts, sessions: all, from: start, to: today, now: now, calendar: calendar)
        let sessions: Int = all.filter { $0.activity == .work && $0.start >= start && $0.start < today }.count
        if list.count < Habitudes.minimumDays || sessions < Habitudes.minimumSessions { return nil }
        self.now = now
        self.calendar = calendar
        days = list

        let tomorrow: Date = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let now0: Day = Habitudes.days(facts: facts, sessions: all, from: today, to: tomorrow, now: now, calendar: calendar).first
            ?? Day(date: today, weekday: calendar.component(.weekday, from: today), kind: .rest)
        self.today = now0
        let expected: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts
        let slots: [ShiftFact] = expected.filter { $0.start < tomorrow && $0.end > today && $0.start >= today }
        let running: ActivityType? = facts.running?.activity
        isLive = running != nil
        hasWorkToday = now0.kind.hasWork || running == .work || slots.contains(where: { $0.activity == .work })
        hasAnythingToday = now0.kind == .taf || now0.kind == .cours || now0.kind == .both || running != nil || !slots.isEmpty
        let evening: Date = today.addingTimeInterval(Double(Habitudes.eveningOut * 60))
        hasWorkTonight = running == .work || slots.contains(where: { $0.activity == .work && $0.end > evening })
        firstToday = slots.map { BilansStats.minuteOfDay($0.start, calendar: calendar) }.min()
        let lastPlanned: Date? = facts.shifts.map { $0.start }.max()
        self.lastPlanned = lastPlanned
        isPlanned = lastPlanned.map { $0 >= today } ?? false
        busyAhead = Set(expected.filter { $0.start >= tomorrow }.map { calendar.startOfDay(for: $0.start) })
        workAhead = expected.filter { $0.start >= tomorrow && $0.activity == .work }.reduce(into: Set<Date>()) { (found: inout Set<Date>, shift: ShiftFact) -> Void in
            found.formUnion(Habitudes.days(from: shift.start, to: shift.end, calendar: calendar))
        }

        let month: DateInterval = FactPeriods.month(now, calendar: calendar)
        let year: DateInterval = FactPeriods.year(now, calendar: calendar)
        let kept: AppFacts = facts.confirmed
        func minutes(_ activity: ActivityType, from: Date, to: Date) -> Int {
            return kept.minutes(in: DateInterval(start: from, end: max(from, to)), activity: activity, now: now, calendar: calendar)
        }
        monthMinutes = minutes(.work, from: month.start, to: month.end)
        monthStudyMinutes = minutes(.education, from: month.start, to: month.end)
        yearMinutes = minutes(.work, from: year.start, to: year.end)
        let worked: Set<Date> = Set(all.filter { $0.activity == .work && $0.start >= year.start }.map { calendar.startOfDay(for: $0.start) })
        yearDays = worked.count
        yearHolidays = worked.filter { SchoolCalendarRules.isPublicHoliday($0, calendar: calendar) }.count
        let last: Date = FactPeriods.month(now, calendar: calendar, offset: -1).start
        if let firstWork = all.first(where: { $0.activity == .work })?.start, firstWork < last, let sameDay = calendar.date(byAdding: .month, value: -1, to: now) {
            let before: Int = minutes(.work, from: last, to: sameDay)
            monthDelta = before == 0 ? nil : monthMinutes - before
        } else {
            monthDelta = nil
        }
        let around: DateInterval = DateInterval(start: today.addingTimeInterval(-14 * 86_400), end: today.addingTimeInterval(14 * 86_400))
        let mornings: [ShiftFact] = facts.shifts.filter { $0.activity == .education && around.contains($0.start) && calendar.component(.hour, from: $0.start) < 10 }
        hasMorningClasses = Set(mornings.map { calendar.startOfDay(for: $0.start) }).count >= 3
        hasSickLeave = facts.leaves.contains(where: { $0.isDelicate && $0.endDay >= start && $0.startDay <= today })
    }

    /// Un jour après l'autre, `to` exclu.
    static func days(facts: AppFacts, sessions: [SessionFact], from: Date, to: Date, now: Date, calendar: Calendar) -> [Day] {
        var bySession: [Date: [SessionFact]] = [:]
        for s in sessions where s.start >= from && s.start < to { bySession[calendar.startOfDay(for: s.start), default: []].append(s) }
        let planned: Set<Date> = Set(facts.shifts.filter { $0.start >= from && $0.start < to && ($0.activity == .work || $0.activity == .education) }
            .map { calendar.startOfDay(for: $0.start) })
        let waiting: Set<Date> = Set(facts.sessions.filter { !$0.isConfirmed && $0.start >= from && $0.start < to }.map { calendar.startOfDay(for: $0.start) })
        var result: [Day] = []
        var date: Date = from
        while date < to {
            let isAway: Bool = facts.leaves.contains(where: { calendar.startOfDay(for: $0.startDay) <= date && calendar.startOfDay(for: $0.endDay) >= date })
            var day: Day = Day(date: date, weekday: calendar.component(.weekday, from: date),
                               kind: isAway || planned.contains(date) || waiting.contains(date) ? .unknown : .rest)
            let list: [SessionFact] = bySession[date] ?? []
            let work: [SessionFact] = list.filter { $0.activity == .work }
            let study: [SessionFact] = list.filter { $0.activity == .education }
            if !work.isEmpty || !study.isEmpty { day.kind = study.isEmpty ? .taf : work.isEmpty ? .cours : .both }
            day.studyFrom = study.map { BilansStats.minuteOfDay($0.start, calendar: calendar) }.min()
            let spans: [(from: Int, to: Int)] = work.map { (s: SessionFact) -> (from: Int, to: Int) in
                let begin: Int = BilansStats.minuteOfDay(s.start, calendar: calendar)
                return (begin, begin + s.exactMinutes(now: now))
            }
            day.from = spans.map { $0.from }.min() ?? 0
            day.to = spans.map { $0.to }.max() ?? 0
            day.minutes = work.reduce(0) { $0 + $1.countedMinutes(base: facts.base, now: now, calendar: calendar) }
            day.isEvening = day.to >= eveningOut && !spans.isEmpty
            day.isMidday = spans.contains(where: { $0.from <= 12 * 60 + 30 && $0.to >= 13 * 60 + 30 })
            day.isSnack = spans.contains(where: { $0.from <= 16 * 60 && $0.to >= 17 * 60 })
            result.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { break }
            date = next
        }
        return result
    }

    /// « 3 mois », ou « 5 semaines » quand tu suis tes heures depuis moins longtemps.
    var spanText: String { return days.count >= 80 ? "3 mois" : "\(max(3, (days.count + 6) / 7)) semaines" }

    // MARK: Comptes

    /// Un ou deux jours fixes dont le samedi ou le dimanche : bosser le week-end est le job même.
    var isWeekendJob: Bool {
        let used: Set<Int> = Set(worked.map { $0.weekday })
        return used.count <= 2 && (used.contains(7) || used.contains(1))
    }

    /// Des samedis finis après 2 h : le dimanche commence au taf.
    var endsOnSundayMorning: Bool { return worked.contains { $0.weekday == 7 && $0.to >= 26 * 60 } }

    var hour: Int { return calendar.component(.hour, from: now) }
    var worked: [Day] { return days.filter { $0.kind.hasWork } }

    /// « 9 samedis sur 12 au taf ».
    func share(_ weekday: Int) -> Part { return share(days.filter { $0.weekday == weekday }, where: { $0.kind.hasWork }) }
    func evenings(_ weekday: Int) -> Part { return share(days.filter { $0.weekday == weekday }, where: { $0.isEvening }) }

    private func share(_ list: [Day], where test: (Day) -> Bool) -> Part {
        var part: Part = Part()
        for day in list where day.kind != .unknown { part.add(test(day)) }
        return part
    }

    /// Sur les seuls jours de taf.
    func working(_ test: (Day) -> Bool) -> Part {
        var part: Part = Part()
        for day in worked { part.add(test(day)) }
        return part
    }

    /// Les quatre dernières semaines.
    var recent: [Day] { return Array(days.suffix(Habitudes.monthDays)) }
    var recentEvenings: Part { return share(recent, where: { $0.isEvening }) }

    /// Jours sans taf ni cours, de `interval`, jusqu'à hier.
    func rests(since date: Date) -> Int { return days.filter { $0.date >= date && $0.kind == .rest }.count }
    func works(since date: Date) -> [Day] { return days.filter { $0.date >= date && $0.kind.hasWork } + (today.kind.hasWork ? [today] : []) }

    /// Jours d'affilée, taf ou cours, jusqu'à aujourd'hui s'il est pris, sinon jusqu'à hier. Zéro si aujourd'hui est libre.
    var streak: Int {
        if !hasAnythingToday { return 0 }
        var count: Int = 1
        for day in days.reversed() {
            if day.kind == .rest || day.kind == .unknown { break }
            count += 1
        }
        return count
    }

    /// Week-ends sans taf, ni samedi ni dimanche. Un week-end à moitié connu ne compte pas.
    var weekends: Part {
        var part: Part = Part()
        for index in days.indices.dropLast() where days[index].weekday == 7 {
            if days[index].kind == .unknown || days[index + 1].kind == .unknown { continue }
            part.add(!isBusyWeekend(index))
        }
        return part
    }

    /// Du taf le samedi ou le dimanche, ou la nuit du vendredi jusqu'au matin.
    private func isBusyWeekend(_ saturday: Int) -> Bool {
        return days[saturday].kind.hasWork || days[saturday + 1].kind.hasWork || (saturday > 0 && days[saturday - 1].eatsNextDay)
    }

    /// Les derniers week-ends d'affilée avec du taf. Un congé ou un week-end à moitié connu coupe la suite.
    var busyWeekendsInARow: Int {
        var count: Int = 0
        for index in days.indices.dropLast().reversed() where days[index].weekday == 7 {
            if days[index].kind == .unknown || days[index + 1].kind == .unknown || !isBusyWeekend(index) { break }
            count += 1
        }
        return count
    }

    /// Le samedi et le dimanche qui viennent sont libres, et le planning va plus loin : ce n'est pas juste pas rempli.
    var isNextWeekendFree: Bool {
        let weekday: Int = calendar.component(.weekday, from: now)
        let saturday: Date = date((7 - weekday) % 7)
        let sunday: Date = date((8 - weekday) % 7)
        if weekday == 1 || weekday == 7 { return !hasWorkToday && !workAhead.contains(sunday) }
        return (lastPlanned.map { $0 > sunday } ?? false) && !workAhead.contains(saturday) && !workAhead.contains(sunday)
    }

    /// Fini après 21 h, repris avant 9 h le lendemain.
    var shortNights: Int {
        return zip(days, days.dropFirst()).filter { $0.kind.hasWork && $0.to >= Habitudes.lateEnd && $1.kind.hasWork && $1.from <= 9 * 60 }.count
    }

    /// La plus longue suite de jours sans taf entre deux jours de taf.
    var longestBreak: Int {
        var best: Int = 0
        var current: Int? = nil
        for day in days {
            if day.kind.hasWork {
                best = max(best, current ?? 0)
                current = 0
            } else if let count = current {
                current = count + 1
            }
        }
        return best
    }

    /// Le jour le plus pris et le plus tranquille, nil s'ils sont deux à égalité.
    var busiest: (weekday: Int, part: Part)? { return extreme(isMost: true) }
    var quietest: (weekday: Int, part: Part)? { return extreme(isMost: false) }

    private func extreme(isMost: Bool) -> (weekday: Int, part: Part)? {
        let list: [(weekday: Int, part: Part)] = (1...7).map { ($0, share($0)) }.filter { $0.part.total >= 4 }
        let ranked: [(weekday: Int, part: Part)] = list.sorted { isMost ? $0.part.percent > $1.part.percent : $0.part.percent < $1.part.percent }
        guard ranked.count >= 5, ranked[0].part.percent != ranked[1].part.percent else { return nil }
        return ranked[0]
    }

    /// Les débuts, au quart d'heure le plus proche, du plus courant au plus rare.
    var starts: [(minute: Int, count: Int)] {
        var counts: [Int: Int] = [:]
        for day in worked { counts[(day.from + 7) / 15 * 15, default: 0] += 1 }
        return counts.map { ($0.key, $0.value) }.sorted { $0.count != $1.count ? $0.count > $1.count : $0.minute < $1.minute }
    }

    /// Dans combien de jours arrive le prochain jour vide, si le planning est rempli au-delà.
    var nextRest: Int? {
        guard isPlanned, let last = lastPlanned else { return nil }
        for offset in 1...6 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today.date), last >= FactPeriods.day(day, calendar: calendar).end else { return nil }
            if !busyAhead.contains(day) { return offset }
        }
        return nil
    }

    func date(_ offset: Int) -> Date { return calendar.date(byAdding: .day, value: offset, to: today.date) ?? today.date }
}
