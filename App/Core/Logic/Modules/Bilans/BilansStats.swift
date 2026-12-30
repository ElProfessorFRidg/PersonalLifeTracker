import Foundation

// Logique pure des bilans : récap, régularité, carte de chaleur, comparaison, semaine, équilibre, retour, fériés.
// Taf et cours d'une session comptent sur son jour de début, comme dans les statistiques.

struct BLRecap: Equatable {
    var workMinutes: Int = 0
    var studyMinutes: Int = 0
    var sessionCount: Int = 0
    var workedDays: Int = 0
    var streak: Int = 0
    var longestDay: Date? = nil
    var longestDayMinutes: Int = 0
    /// Arrivée la plus tôt au taf ou en cours, en minutes depuis minuit.
    var earliestArrival: Int? = nil
    var topPlace: String? = nil
}

struct BLRegularity: Equatable {
    /// Nombre de sessions utilisées.
    var sample: Int = 0
    var meanDurationMinutes: Int = 0
    var daysPerWeek: Double = 0
    /// Écart médian réel moins prévu, en minutes (négatif : en avance). nil sous le seuil.
    var medianArrivalDelta: Int? = nil
    var plannedSample: Int = 0
    /// Les mêmes écarts, un par arrivée.
    var arrivalDeltas: [Int] = []
    var weekdays: [BLWeekdayRow] = []
}

struct BLWeekdayRow: Identifiable, Equatable {
    /// 1 lundi ... 7 dimanche.
    let id: Int
    let count: Int
    let meanArrival: Int
    let meanDeparture: Int
    let meanDuration: Int
}

struct BLCell: Equatable {
    var work: Int = 0
    var study: Int = 0
    var doubt: Bool = false
}

struct BLComparison: Equatable {
    /// Minutes par semaine, sur tes dernières semaines puis sur celles d'avant.
    let current: Int
    let average: Int
    /// Semaines d'avant comptées dans la moyenne.
    let periods: Int
    /// Écart en pourcentage, arrondi.
    let percent: Int
    /// Jour de semaine (1 lundi) qui explique le plus l'écart.
    let topWeekday: Int
    /// Minutes de lundi à dimanche d'une semaine moyenne, maintenant puis avant.
    let recentDays: [Int]
    let earlierDays: [Int]
}

struct BLHoliday: Identifiable, Equatable {
    var id: Date { return date }
    let date: Date
    let name: String
}

enum BilansStats {
    static let weekdayInitials: [String] = ["L", "M", "M", "J", "V", "S", "D"]
    static let minimumSample: Int = 5
    static let weekdayNames: [String] = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]

    static func weekdayIndex(_ date: Date, calendar: Calendar) -> Int {
        return (calendar.component(.weekday, from: date) + 5) % 7 + 1
    }

    static func minuteOfDay(_ date: Date, calendar: Calendar) -> Int {
        let c: DateComponents = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// Le 1er janvier, janvier est vide : on ouvre sur décembre, et sur l'année qui vient de finir. -1 ou 0.
    static func opening(isYear: Bool, facts: AppFacts, now: Date, calendar: Calendar) -> Int {
        func count(_ offset: Int) -> Int {
            return tracked(facts, in: isYear ? FactPeriods.year(now, calendar: calendar, offset: offset) : FactPeriods.month(now, calendar: calendar, offset: offset)).count
        }
        return count(0) < 3 && count(-1) >= 3 ? -1 : 0
    }

    static func tracked(_ facts: AppFacts, in interval: DateInterval) -> [SessionFact] {
        return facts.sessions.filter { (s: SessionFact) -> Bool in
            return (s.activity == .work || s.activity == .education) && s.start >= interval.start && s.start < interval.end
        }
    }

    // MARK: Récap

    static func recap(facts: AppFacts, in interval: DateInterval, now: Date, calendar: Calendar) -> BLRecap {
        var r: BLRecap = BLRecap()
        var perDay: [Date: Int] = [:]
        var perPlace: [String: Int] = [:]
        var workDays: Set<Date> = []
        for s in tracked(facts, in: interval) {
            let m: Int = s.countedMinutes(base: facts.base, now: now, calendar: calendar)
            let day: Date = calendar.startOfDay(for: s.start)
            if s.activity == .work { workDays.insert(day) }
            r.sessionCount += 1
            perDay[day, default: 0] += m
            if let name = s.placeName { perPlace[name, default: 0] += m }
            let arrival: Int = minuteOfDay(s.start, calendar: calendar)
            r.earliestArrival = min(r.earliestArrival ?? arrival, arrival)
        }
        if r.sessionCount > 0 {
            // Le même total que Statistiques : une nuit de dimanche se partage entre les deux semaines.
            r.workMinutes = facts.minutes(in: interval, activity: .work, now: now, calendar: calendar)
            r.studyMinutes = facts.minutes(in: interval, activity: .education, now: now, calendar: calendar)
        }
        r.workedDays = workDays.count
        var run: Int = 0
        var previous: Date? = nil
        for day in workDays.sorted() {
            if let p = previous, calendar.date(byAdding: .day, value: 1, to: p) == day { run += 1 } else { run = 1 }
            r.streak = max(r.streak, run)
            previous = day
        }
        if let best = perDay.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) {
            r.longestDay = best.key
            r.longestDayMinutes = best.value
        }
        r.topPlace = perPlace.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key })?.key
        return r
    }

    // MARK: Régularité

    static func median(_ values: [Int]) -> Int? {
        if values.isEmpty { return nil }
        let sorted: [Int] = values.sorted()
        let mid: Int = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }

    /// Sessions finies qui attendent une réponse. `activity` : celles qui comptent pour l'écran, plus celles sans activité connue.
    static func pending(facts: AppFacts, activity: ActivityType?) -> [SessionFact] {
        facts.sessions.filter { (s: SessionFact) -> Bool in
            guard s.end != nil, !s.isConfirmed || s.hasDoubt || s.activity == .unknown else { return false }
            guard let wanted = activity else { return true }
            return s.activity == wanted || s.activity == .unknown
        }
    }

    /// Sessions confirmées et terminées d'une activité sur les `weeks` dernières semaines.
    static func regularity(facts: AppFacts, activity: ActivityType, weeks: Int, now: Date, calendar: Calendar) -> BLRegularity {
        let from: Date = calendar.date(byAdding: .day, value: -7 * weeks, to: now) ?? now
        let list: [SessionFact] = facts.sessions.filter { $0.activity == activity && $0.isConfirmed && $0.end != nil && $0.start >= from && $0.start <= now }
        var result: BLRegularity = BLRegularity()
        result.sample = list.count
        if list.isEmpty { return result }
        let total: Int = list.reduce(0) { $0 + $1.exactMinutes(now: now) }
        result.meanDurationMinutes = total / list.count
        // Suivi commencé il y a une semaine : on ne divise pas par quatre.
        let first: Date = facts.sessions.filter { $0.activity == activity }.map { $0.start }.min() ?? from
        let tracked: Int = ((calendar.dateComponents([.day], from: calendar.startOfDay(for: max(from, first)), to: calendar.startOfDay(for: now)).day ?? 0) + 7) / 7
        result.daysPerWeek = Double(Set(list.map { calendar.startOfDay(for: $0.start) }).count) / Double(min(max(1, weeks), max(1, tracked)))

        var deltas: [Int] = []
        let planned: [ShiftFact] = facts.shifts.filter { $0.activity == activity }
        for s in list {
            let near: ShiftFact? = planned
                .filter { abs($0.start.timeIntervalSince(s.start)) <= 3 * 3600 }
                .min(by: { abs($0.start.timeIntervalSince(s.start)) < abs($1.start.timeIntervalSince(s.start)) })
            if let shift = near { deltas.append(Int(s.start.timeIntervalSince(shift.start) / 60)) }
        }
        result.plannedSample = deltas.count
        result.arrivalDeltas = deltas
        result.medianArrivalDelta = deltas.count >= minimumSample ? median(deltas) : nil

        for index in 1...7 {
            let day: [SessionFact] = list.filter { weekdayIndex($0.start, calendar: calendar) == index }
            if day.isEmpty { continue }
            let arrivals: Int = day.reduce(0) { $0 + minuteOfDay($1.start, calendar: calendar) }
            // Une fin à 0 h 30 suit 23 h 30 : la moyenne tombe à minuit, pas à midi.
            let departures: Int = day.reduce(0) { $0 + minuteOfDay($1.start, calendar: calendar) + Int(($1.end ?? now).timeIntervalSince($1.start)) / 60 }
            let durations: Int = day.reduce(0) { $0 + $1.exactMinutes(now: now) }
            result.weekdays.append(BLWeekdayRow(id: index, count: day.count, meanArrival: arrivals / day.count,
                                                meanDeparture: departures / day.count % 1440, meanDuration: durations / day.count))
        }
        return result
    }

    // MARK: Carte de chaleur

    static func cells(facts: AppFacts, in interval: DateInterval, now: Date, calendar: Calendar) -> [Date: BLCell] {
        var result: [Date: BLCell] = [:]
        for s in tracked(facts, in: interval) {
            let day: Date = calendar.startOfDay(for: s.start)
            var cell: BLCell = result[day] ?? BLCell()
            let m: Int = s.countedMinutes(base: facts.base, now: now, calendar: calendar)
            if s.activity == .work { cell.work += m } else { cell.study += m }
            if !s.isConfirmed { cell.doubt = true }
            result[day] = cell
        }
        return result
    }

    /// 0 rien, 1 moins de 3 h, 2 moins de 6 h, 3 moins de 8 h, 4 au-delà.
    static func level(minutes: Int) -> Int {
        if minutes <= 0 { return 0 }
        if minutes < 180 { return 1 }
        if minutes < 360 { return 2 }
        if minutes < 480 { return 3 }
        return 4
    }

    // MARK: Comparaison

    static let recentWeeks: Int = 4
    static let earlierWeeks: Int = 12

    /// Semaines finies avec des heures notées, parmi celles que la comparaison regarde. `needed` : le minimum pour comparer.
    static let needed: Int = 6

    static func notedWeeks(facts: AppFacts, activity: ActivityType, now: Date, calendar: Calendar) -> Int {
        return (1...recentWeeks + earlierWeeks).filter { (back: Int) -> Bool in
            let week: DateInterval = FactPeriods.week(now, calendar: calendar, offset: -back)
            return facts.sessions.contains { $0.activity == activity && $0.isConfirmed && $0.start >= week.start && $0.start < week.end }
        }.count
    }

    /// Minutes de lundi à dimanche, il y a `back` semaines. Nil : semaine vide ou en congé.
    private static func weekdayMinutes(_ back: Int, facts: AppFacts, activity: ActivityType, now: Date, calendar: Calendar) -> [Int]? {
        let week: DateInterval = FactPeriods.week(now, calendar: calendar, offset: -back)
        let isAway: Bool = activity == .work && facts.leaves.contains {
            calendar.startOfDay(for: $0.startDay) < week.end && calendar.startOfDay(for: $0.endDay) >= week.start
        }
        if isAway { return nil }
        var values: [Int] = [Int](repeating: 0, count: 7)
        for s in facts.sessions where s.activity == activity && s.isConfirmed && s.start >= week.start && s.start < week.end {
            values[weekdayIndex(s.start, calendar: calendar) - 1] += s.countedMinutes(base: facts.base, now: now, calendar: calendar)
        }
        return values.contains(where: { $0 > 0 }) ? values : nil
    }

    /// En attendant six semaines : la dernière finie face à la dernière travaillée avant elle.
    static func lastTwoWeeks(facts: AppFacts, activity: ActivityType, now: Date, calendar: Calendar) -> BLComparison? {
        let weeks: [[Int]] = (1...recentWeeks + earlierWeeks).compactMap { weekdayMinutes($0, facts: facts, activity: activity, now: now, calendar: calendar) }
        guard weeks.count >= 2 else { return nil }
        let current: Int = weeks[0].reduce(0, +)
        let average: Int = weeks[1].reduce(0, +)
        let sign: Int = current >= average ? 1 : -1
        let top: Int = (0..<7).max(by: { (weeks[0][$0] - weeks[1][$0]) * sign < (weeks[0][$1] - weeks[1][$1]) * sign }) ?? 0
        return BLComparison(current: current, average: average, periods: 1, percent: Int((Double(current - average) / Double(average) * 100).rounded()), topWeekday: top + 1,
                            recentDays: weeks[0], earlierDays: weeks[1])
    }

    /// Tes 4 dernières semaines finies face aux 12 d'avant, en moyenne par semaine. Que des semaines entières : avec un taf sur deux ou
    /// trois jours, « du 1er au 23 » n'a pas le même nombre de samedis d'un mois à l'autre. Semaines vides et congés à part.
    static func weekComparison(facts: AppFacts, activity: ActivityType, now: Date, calendar: Calendar) -> BLComparison? {
        func mean(_ weeks: [[Int]]) -> [Int] {
            return (0..<7).map { (i: Int) -> Int in weeks.reduce(0) { $0 + $1[i] } / weeks.count }
        }
        func total(_ weeks: [[Int]]) -> Int {
            return weeks.reduce(0) { $0 + $1.reduce(0, +) } / weeks.count
        }
        let recent: [[Int]] = (1...recentWeeks).compactMap { weekdayMinutes($0, facts: facts, activity: activity, now: now, calendar: calendar) }
        let earlier: [[Int]] = (recentWeeks + 1...recentWeeks + earlierWeeks).compactMap { weekdayMinutes($0, facts: facts, activity: activity, now: now, calendar: calendar) }
        if recent.count < 2 || earlier.count < 4 { return nil }
        let mine: [Int] = mean(recent)
        let averages: [Int] = mean(earlier)
        let current: Int = total(recent)
        let average: Int = total(earlier)
        if average == 0 { return nil }
        let percent: Int = Int((Double(current - average) / Double(average) * 100).rounded())
        let sign: Int = current >= average ? 1 : -1
        let top: Int = (0..<7).max(by: { (mine[$0] - averages[$0]) * sign < (mine[$1] - averages[$1]) * sign }) ?? 0
        return BLComparison(current: current, average: average, periods: earlier.count, percent: percent, topWeekday: top + 1,
                            recentDays: mine, earlierDays: averages)
    }

    // MARK: Fin de semaine

    /// Prochain bloc de jours choisis (indices 1 lundi ... 7 dimanche), aujourd'hui compris.
    /// Le premier jour de ta prochaine fin de semaine, choisie dans les notifications. Aujourd'hui sans choix.
    static func nextRestDay(raw: String, now: Date, calendar: Calendar) -> Date {
        let days: Set<Int> = Set(raw.compactMap { $0.wholeNumberValue })
        return nextBlock(selected: days, from: now, calendar: calendar).first ?? calendar.startOfDay(for: now)
    }

    static func nextBlock(selected: Set<Int>, from now: Date, calendar: Calendar) -> [Date] {
        if selected.isEmpty { return [] }
        var day: Date = calendar.startOfDay(for: now)
        var block: [Date] = []
        for _ in 0..<14 {
            if selected.contains(weekdayIndex(day, calendar: calendar)) {
                block.append(day)
                if block.count == 7 { break }
            } else if !block.isEmpty {
                break
            }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        }
        return block
    }

    // MARK: Équilibre

    struct DayBalance: Identifiable, Equatable {
        var id: Date { return day }
        let day: Date
        let work: Int
        let study: Int
        let shopping: Int
        let travel: Int
        let free: Int
    }

    /// Durée de la plage de sommeil en minutes, passage de minuit compris.
    static func sleepMinutes(fromHour: Int, toHour: Int) -> Int {
        return ((toHour - fromHour + 24) % 24) * 60
    }

    /// Jours terminés de la semaine seulement. Le temps libre est une estimation : 24 h moins sommeil et activités.
    static func balance(facts all: AppFacts, week: DateInterval, sleep: Int, now: Date, calendar: Calendar) -> [DayBalance] {
        var facts: AppFacts = all
        facts.sessions = all.sessions.filter { $0.isConfirmed }
        let today: Date = calendar.startOfDay(for: now)
        return FactPeriods.days(in: week, calendar: calendar).filter { $0 < today }.map { (day: Date) -> DayBalance in
            let interval: DateInterval = FactPeriods.day(day, calendar: calendar)
            let work: Int = facts.minutes(in: interval, activity: .work, now: now, calendar: calendar)
            let study: Int = facts.minutes(in: interval, activity: .education, now: now, calendar: calendar)
            let travel: Int = facts.minutes(in: interval, activity: .travel, now: now, calendar: calendar)
            let shopping: Int = facts.minutes(in: interval, activity: .shopping, now: now, calendar: calendar)
            let busy: Int = work + study + shopping + travel
            let free: Int = max(0, 1440 - sleep - busy)
            return DayBalance(day: day, work: work, study: study, shopping: shopping, travel: travel, free: free)
        }
    }

    // MARK: Retour

    /// Absence à raconter : congé d'au moins `minimumDays` jours terminé depuis moins de 7 jours,
    /// sinon trou d'au moins `minimumDays` jours entre les deux dernières sessions, la reprise datant de moins de 7 jours.
    static func absence(facts: AppFacts, minimumDays: Int, now: Date, calendar: Calendar) -> DateInterval? {
        let today: Date = calendar.startOfDay(for: now)
        func days(_ a: Date, _ b: Date) -> Int { return calendar.dateComponents([.day], from: a, to: b).day ?? 0 }
        for leave in facts.leaves.reversed() {
            let first: Date = calendar.startOfDay(for: leave.startDay)
            let last: Date = calendar.startOfDay(for: leave.endDay)
            let since: Int = days(last, today)
            if since >= 1 && since <= 7 && days(first, last) + 1 >= minimumDays {
                return DateInterval(start: first, end: FactPeriods.day(last, calendar: calendar).end)
            }
        }
        let dates: [Date] = facts.sessions.filter { $0.activity == .work || $0.activity == .education }.map { calendar.startOfDay(for: $0.start) }
        if dates.count < 2 { return nil }
        for i in stride(from: dates.count - 1, to: 0, by: -1) {
            if days(dates[i], today) > 7 { break }
            if days(dates[i - 1], dates[i]) - 1 >= minimumDays {
                return DateInterval(start: FactPeriods.day(dates[i - 1], calendar: calendar).end, end: dates[i])
            }
        }
        return nil
    }

    // MARK: Jours fériés

    static func holidays(year: Int, calendar: Calendar) -> [BLHoliday] {
        let names: [Int: String] = [101: "Jour de l'an", 501: "Fête du Travail", 508: "Victoire 1945", 714: "Fête nationale",
                                    815: "Assomption", 1101: "Toussaint", 1111: "Armistice 1918", 1225: "Noël"]
        let easter = FrenchHolidays.easter(year: year)
        var movable: [Int: String] = [:]
        let base: DateComponents = DateComponents(year: year, month: easter.month, day: easter.day, hour: 12)
        if let sunday = calendar.date(from: base) {
            for (offset, name) in [(1, "Lundi de Pâques"), (39, "Ascension"), (50, "Lundi de Pentecôte")] {
                if let d = calendar.date(byAdding: .day, value: offset, to: sunday) {
                    let c: DateComponents = calendar.dateComponents([.month, .day], from: d)
                    movable[(c.month ?? 0) * 100 + (c.day ?? 0)] = name
                }
            }
        }
        return FrenchHolidays.keys(year: year, calendar: calendar).sorted().compactMap { (key: Int) -> BLHoliday? in
            guard let date = calendar.date(from: DateComponents(year: year, month: key / 100, day: key % 100)) else { return nil }
            let name: String = names[key] ?? movable[key] ?? "Jour férié"
            return BLHoliday(date: date, name: name)
        }
    }

    /// Pont possible : férié un mardi (poser le lundi) ou un jeudi (poser le vendredi).
    static func bridge(for date: Date, calendar: Calendar) -> Date? {
        switch weekdayIndex(date, calendar: calendar) {
        case 2: return calendar.date(byAdding: .day, value: -1, to: date)
        case 4: return calendar.date(byAdding: .day, value: 1, to: date)
        default: return nil
        }
    }
}
