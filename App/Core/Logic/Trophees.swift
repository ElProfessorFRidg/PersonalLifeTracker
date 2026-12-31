import Foundation

/// Une collection de pin's, un par habitude. Chacun change de métal à chaque palier.
enum TropheeKind: String, CaseIterable, Identifiable {
    case hours, days, onTime, contract, evenings, mornings, sundays, holidays, rest, weekends, study, both, weeks

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .hours: return "Au compteur"
        case .days: return "Fidèle au poste"
        case .onTime: return "Pile à l'heure"
        case .contract: return "Contrat rempli"
        case .evenings: return "Couche-tard"
        case .mornings: return "Lève-tôt"
        case .sundays: return "Même le dimanche"
        case .holidays: return "Férié, et alors ?"
        case .rest: return "Vraie pause"
        case .weekends: return "Week\u{2011}end sacré"
        case .study: return "Bien assis"
        case .both: return "Double vie"
        case .weeks: return "Habitué"
        }
    }

    var symbol: String {
        switch self {
        case .hours: return "clock.fill"
        case .days: return "briefcase.fill"
        case .onTime: return "target"
        case .contract: return "checkmark"
        case .evenings: return "moon.stars.fill"
        case .mornings: return "sunrise.fill"
        case .sundays: return "cup.and.saucer.fill"
        case .holidays: return "flag.fill"
        case .rest: return "bed.double.fill"
        case .weekends: return "beach.umbrella.fill"
        case .study: return "book.fill"
        case .both: return "arrow.triangle.2.circlepath"
        case .weeks: return "calendar"
        }
    }

    var levels: [Int] {
        switch self {
        case .hours: return [10, 50, 100, 250, 500, 1000, 2000]
        case .days: return [1, 10, 50, 100, 200, 365]
        case .onTime: return [5, 10, 25, 50, 100, 200]
        case .contract: return [1, 5, 10, 25, 52]
        case .evenings: return [1, 10, 25, 50, 100]
        case .mornings: return [1, 5, 10, 25, 50]
        case .sundays: return [1, 5, 10, 25, 50]
        case .holidays: return [1, 3, 5, 10]
        case .rest: return [3, 5, 7, 10, 14]
        case .weekends: return [1, 5, 10, 25, 50]
        case .study: return [10, 50, 100, 250, 500]
        case .both: return [1, 5, 10, 25, 50]
        case .weeks: return [4, 12, 26, 52, 104]
        }
    }

    /// « 100 h de taf », « 1 dimanche au taf ».
    func text(_ count: Int) -> String {
        func many(_ one: String, _ more: String) -> String { return DonneesText.plural(count, one, more) }
        switch self {
        case .hours: return "\(count) h de taf"
        case .days: return many("jour travaillé", "jours travaillés")
        case .onTime: return many("arrivée à l'heure", "arrivées à l'heure")
        case .contract: return many("semaine au contrat", "semaines au contrat")
        case .evenings: return many("fin après 21 h", "fins après 21 h")
        case .mornings: return many("début avant 8 h", "débuts avant 8 h")
        case .sundays: return many("dimanche au taf", "dimanches au taf")
        case .holidays: return many("férié travaillé", "fériés travaillés")
        case .rest: return many("jour sans taf", "jours sans taf")
        case .weekends: return many("week-end sans taf", "week-ends sans taf")
        case .study: return "\(count) h de cours"
        case .both: return many("jour taf et cours", "jours taf et cours")
        case .weeks: return many("semaine suivie", "semaines suivies")
        }
    }

    /// « encore 12 h », « encore 3 ».
    func missing(_ count: Int) -> String {
        return self == .hours || self == .study ? "encore \(count) h" : "encore \(count)"
    }
}

/// Où en est un pin's : le compte d'aujourd'hui, et le jour où chaque palier est tombé.
struct Trophee: Identifiable, Equatable {
    let kind: TropheeKind
    let count: Int
    /// Un jour par palier atteint, dans l'ordre.
    let dates: [Date]

    var id: String { return kind.rawValue }
    var level: Int { return dates.count }
    var isUnlocked: Bool { return level > 0 }
    var next: Int? { return level < kind.levels.count ? kind.levels[level] : nil }
    /// Du palier d'avant au suivant.
    var progress: Double {
        guard let next = next else { return 1 }
        let from: Int = level == 0 ? 0 : kind.levels[level - 1]
        return min(1, max(0, Double(count - from) / Double(next - from)))
    }
    /// Le palier atteint, ou le premier à atteindre.
    var headline: String { return kind.text(level == 0 ? kind.levels[0] : kind.levels[level - 1]) }
    var metal: String? { return level == 0 ? nil : Trophees.metals[min(level, Trophees.metals.count) - 1] }
}

/// Les trophées, comptés sur les sessions confirmées. Pur : rien n'est gardé, tout se recompte.
enum Trophees {
    static let key: String = "plt.trophies.seen"
    static let metals: [String] = ["Bronze", "Argent", "Or", "Platine", "Saphir", "Rubis", "Opale"]
    static let eveningEnd: Int = 21 * 60
    static let morningStart: Int = 8 * 60
    /// Une ou deux minutes après, c'est encore à l'heure.
    static let lateMinutes: Double = 2

    /// Une session, avec tout ce que le calendrier en dit, lu une seule fois.
    private struct Lived {
        let fact: SessionFact
        let day: Date
        /// Numéro du jour : 0 est un lundi.
        let number: Int
        let minute: Int
    }

    static func all(facts: AppFacts, now: Date, calendar: Calendar) -> [Trophee] {
        let zone: Int = calendar.timeZone.secondsFromGMT(for: now)
        func number(_ day: Date) -> Int { return Int(((day.timeIntervalSinceReferenceDate + Double(zone) + 43_200) / 86_400).rounded(.down)) }
        let done: [Lived] = facts.sessions.compactMap { (s: SessionFact) -> Lived? in
            guard s.isConfirmed && s.end != nil && s.start <= now && (s.activity == .work || s.activity == .education) else { return nil }
            let day: Date = calendar.startOfDay(for: s.start)
            return Lived(fact: s, day: day, number: number(day), minute: SessionDurations.minute(of: s.start, calendar: calendar).ofDay)
        }
        let work: [Lived] = done.filter { $0.fact.activity == .work }
        let study: [Lived] = done.filter { $0.fact.activity == .education }
        /// Un seul par jour, ou par semaine, dans l'ordre.
        func days(_ list: [Lived], by size: Int = 1) -> [Date] {
            var last: Int? = nil
            var result: [Date] = []
            for l in list where last != l.number / size {
                last = l.number / size
                result.append(l.day)
            }
            return result
        }
        let workDays: [Date] = days(work)
        let studyNumbers: Set<Int> = Set(study.map { $0.number })
        let hasStudy: Bool = !study.isEmpty || facts.places.contains(where: { $0.type == .cours })

        var result: [Trophee] = [hours(.hours, work, facts: facts, now: now, calendar: calendar), counted(.days, workDays)]
        if facts.shifts.contains(where: { $0.activity == .work }) {
            let shifts: [Int: [ShiftFact]] = Dictionary(grouping: facts.shifts.filter { $0.activity == .work }, by: { near($0.start) })
            result.append(counted(.onTime, days(work.filter { (l: Lived) -> Bool in
                let slot: Int = near(l.fact.start)
                return isOnTime(l.fact, shifts: (slot - 1...slot + 1).flatMap { shifts[$0] ?? [] })
            })))
        }
        if facts.contracts.contains(where: { $0.weeklyHours > 0 }) {
            result.append(counted(.contract, fullWeeks(work, facts: facts, now: now, calendar: calendar)))
        }
        result.append(counted(.evenings, days(work.filter { $0.minute + $0.fact.exactMinutes(now: now) >= eveningEnd })))
        result.append(counted(.mornings, days(work.filter { $0.minute >= 4 * 60 && $0.minute < morningStart })))
        result.append(counted(.sundays, days(work.filter { $0.number % 7 == 6 })))
        var holidays: Set<Date> = []
        if let first = workDays.first, let last = workDays.last {
            for year in calendar.component(.year, from: first)...calendar.component(.year, from: last) {
                holidays.formUnion(SchoolCalendarRules.publicHolidays(year: year, calendar: calendar).map { $0.day })
            }
        }
        result.append(counted(.holidays, workDays.filter { holidays.contains($0) }))
        let free: (longest: Int, dates: [Int: Date], weekends: [Date]) = pauses(work: work, facts: facts, number: number, calendar: calendar)
        result.append(Trophee(kind: .rest, count: free.longest, dates: TropheeKind.rest.levels.compactMap { free.dates[$0] }))
        result.append(counted(.weekends, free.weekends))
        if hasStudy {
            result.append(hours(.study, study, facts: facts, now: now, calendar: calendar))
            if !work.isEmpty { result.append(counted(.both, days(work.filter { studyNumbers.contains($0.number) }))) }
        }
        result.append(counted(.weeks, days(done, by: 7)))
        return result
    }

    /// Range les créneaux par paquets de 24 h : une session ne se compare qu'à ses voisins.
    private static func near(_ date: Date) -> Int { return Int((date.timeIntervalSinceReferenceDate / 86_400).rounded(.down)) }

    /// Le plus proche d'être gagné, hors ceux qui n'ont pas commencé.
    static func closest(_ list: [Trophee]) -> Trophee? {
        return list.filter { $0.next != nil && $0.progress > 0 && $0.kind != .rest }.max(by: { $0.progress < $1.progress })
    }

    // MARK: Nouveaux paliers

    static func seen(_ stored: String) -> [String: Int] {
        var result: [String: Int] = [:]
        for part in stored.split(separator: ",") {
            let pair: [Substring] = part.split(separator: ":")
            if pair.count == 2, let level = Int(pair[1]) { result[String(pair[0])] = level }
        }
        return result
    }

    static func stored(_ list: [Trophee]) -> String {
        return list.map { "\($0.id):\($0.level)" }.joined(separator: ",")
    }

    /// Gagnés depuis la dernière visite. Rien la toute première fois : tout serait nouveau.
    static func fresh(_ list: [Trophee], stored: String?) -> [Trophee] {
        guard let stored = stored, !stored.isEmpty else { return [] }
        let known: [String: Int] = seen(stored)
        return list.filter { $0.level > (known[$0.id] ?? 0) }
    }

    // MARK: Comptes

    private static func counted(_ kind: TropheeKind, _ days: [Date]) -> Trophee {
        return Trophee(kind: kind, count: days.count, dates: kind.levels.filter { $0 <= days.count }.map { days[$0 - 1] })
    }

    private static func hours(_ kind: TropheeKind, _ list: [Lived], facts: AppFacts, now: Date, calendar: Calendar) -> Trophee {
        var minutes: Int = 0
        var dates: [Date] = []
        for l in list {
            minutes += l.fact.countedMinutes(base: facts.base, now: now, calendar: calendar)
            while dates.count < kind.levels.count && minutes >= kind.levels[dates.count] * 60 { dates.append(l.day) }
        }
        return Trophee(kind: kind, count: minutes / 60, dates: dates)
    }

    /// Arrivé avant l'heure prévue, ou dans les deux minutes.
    static func isOnTime(_ s: SessionFact, shifts: [ShiftFact]) -> Bool {
        guard let end = s.end else { return false }
        var best: TimeInterval? = nil
        for shift in shifts where shift.activity == .work && shift.start < end && shift.end > s.start {
            let gap: TimeInterval = s.start.timeIntervalSince(shift.start)
            if best.map({ abs(gap) < abs($0) }) ?? true { best = gap }
        }
        guard let gap = best else { return false }
        return gap >= -45 * 60 && gap <= lateMinutes * 60
    }

    /// Semaines finies où les heures du contrat y sont.
    private static func fullWeeks(_ work: [Lived], facts: AppFacts, now: Date, calendar: Calendar) -> [Date] {
        var minutes: [Int: Int] = [:]
        var order: [(week: Int, day: Date)] = []
        for l in work {
            let week: Int = l.number / 7
            if minutes[week] == nil { order.append((week, l.day)) }
            minutes[week, default: 0] += l.fact.countedMinutes(base: facts.base, now: now, calendar: calendar)
        }
        return order.compactMap { (item: (week: Int, day: Date)) -> Date? in
            let done: Int = minutes[item.week] ?? 0
            guard let contract = facts.weekContract(on: item.day, calendar: calendar), contract.weeklyHours > 0 else { return nil }
            let week: DateInterval = FactPeriods.week(item.day, calendar: calendar)
            guard week.end <= now else { return nil }
            if done >= Int((contract.weeklyHours * 60).rounded()) { return week.start }
            // Moins d'heures attendues seulement avec un congé, ou un contrat qui commence ou finit là.
            let isCut: Bool = facts.leaves.contains(where: { $0.startDay < week.end && $0.endDay >= week.start.addingTimeInterval(-86_400) })
                || contract.start > week.start || (contract.end.map { $0 < week.end } ?? false)
            guard isCut, let target = ContractHoursInputs.target(facts: facts, week: week, now: now, calendar: calendar) else { return nil }
            return done >= target.minutes ? week.start : nil
        }
    }

    /// Entre deux jours de taf seulement : avant le premier et après le dernier, on ne sait pas.
    private static func pauses(work: [Lived], facts: AppFacts, number: (Date) -> Int, calendar: Calendar) -> (longest: Int, dates: [Int: Date], weekends: [Date]) {
        guard let first = work.first, let last = work.last, first.number < last.number else { return (0, [:], []) }
        func isInside(_ date: Date) -> Bool { return date >= first.day && date <= last.day }
        // Une session pas confirmée, ou un créneau sans réponse : ce jour-là n'est pas un repos.
        let unsure: [Date] = facts.sessions.filter { $0.activity == .work && !$0.isConfirmed && isInside($0.start) }.map { $0.start }
        let known: Set<Int> = Set(work.map { $0.number })
        let planned: [Date] = facts.shifts.filter { $0.activity == .work && isInside($0.start) }.compactMap { (s: ShiftFact) -> Date? in
            if known.contains(number(calendar.startOfDay(for: s.start))) { return nil }
            return PlanningWeekRules.isOnLeave(s, leaves: facts.leaves, calendar: calendar) ? nil : s.start
        }
        var busy: Set<Int> = known.union((unsure + planned).map { number(calendar.startOfDay(for: $0)) })
        // Malade ou en deuil, ce n'est pas une pause.
        for leave in facts.leaves where leave.isDelicate && leave.endDay >= leave.startDay {
            busy.formUnion(number(calendar.startOfDay(for: leave.startDay))...number(calendar.startOfDay(for: leave.endDay)))
        }
        func date(_ n: Int) -> Date { return calendar.date(byAdding: .day, value: n - first.number, to: first.day) ?? first.day }
        // Une nuit finie le samedi matin : ce week-end-là a commencé au taf.
        let nights: Set<Int> = Set(work.filter { (one: Lived) -> Bool in one.fact.end.map { Habitudes.days(from: one.fact.start, to: $0, calendar: calendar).count > 1 } ?? false }.map { $0.number })
        var longest: Int = 0
        var dates: [Int: Date] = [:]
        var weekends: [Date] = []
        var run: Int = 0
        for n in first.number..<last.number {
            run = busy.contains(n) ? 0 : run + 1
            if run > longest {
                longest = run
                if TropheeKind.rest.levels.contains(run) { dates[run] = date(n) }
            }
            if n % 7 == 6 && run >= 2 && !nights.contains(n - 2) { weekends.append(date(n)) }
        }
        return (longest, dates, weekends)
    }
}
