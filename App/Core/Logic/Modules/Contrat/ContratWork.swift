import Foundation

// Logique pure des modules de temps de travail : employeurs, repos, âge, compteurs, sites, temps annexes, expérience.

struct CTEmployerTotal: Identifiable, Equatable {
    let id: UUID?
    let name: String
    let minutes: Int
    let gross: Double?
    /// Vrai si une partie des heures n'a pas de taux connu : le brut est alors partiel.
    let grossIsPartial: Bool
}

struct CTOverlap: Identifiable, Equatable {
    let id: String
    let start: Date
    let minutes: Int
    let planned: Bool
    /// Session qui commence la dernière, pour l'ouvrir. Nil pour un créneau prévu.
    var sessionID: UUID? = nil
}

struct CTWorkSpan: Equatable {
    let start: Date
    let end: Date
    var id: UUID? = nil
    /// Tes pauses non payées : ni dans la durée du jour, ni dans un bloc sans arrêt.
    var unpaid: [BreakInterval] = []

    /// Les morceaux travaillés sans coupure.
    var blocks: [DateInterval] { return BreaksRules.workedIntervals(unpaid, from: start, to: end, now: end) }
    var minutes: Int { return blocks.reduce(0) { $0 + Int($1.duration.rounded()) } / 60 }
}

enum ContratWork {
    static func workSessions(_ facts: AppFacts) -> [SessionFact] {
        return facts.sessions.filter { $0.activity == .work }
    }

    /// « dont 8 h à confirmer » : comptées ici, pas encore dans la paie. nil quand tout est confirmé.
    static func waitingNote(_ facts: AppFacts, in interval: DateInterval, now: Date, calendar: Calendar) -> String? {
        let minutes: Int = workSessions(facts)
            .filter { !$0.isConfirmed }
            .reduce(0) { $0 + $1.countedSeconds(in: interval, base: facts.base, now: now, calendar: calendar) } / 60
        return minutes > 0 ? "dont \(Formatting.duration(minutes: minutes)) à confirmer" : nil
    }

    /// Le temps fait après l'heure prévue, à cinq minutes près. nil sous dix minutes ou sans créneau.
    static func overrunMinutes(_ s: SessionFact, shifts: [ShiftFact]) -> Int? {
        guard s.activity == .work, let end = s.end,
              let shift = shifts.last(where: { $0.activity == .work && $0.start < end && $0.end > s.start }) else { return nil }
        let minutes: Int = Int(end.timeIntervalSince(shift.end)) / 60
        return minutes < 10 ? nil : min(480, (minutes + 2) / 5 * 5)
    }

    // MARK: Plusieurs employeurs

    /// Employeur d'une session : choix mémorisé pour le lieu, contrat rattaché au lieu, créneau prévu, sinon le seul employeur.
    static func employerID(of s: SessionFact, facts: AppFacts, placeMemory: [UUID: UUID], now: Date, calendar: Calendar) -> UUID? {
        if let place = s.placeID {
            if let known = placeMemory[place] { return known }
            let day: Date = calendar.startOfDay(for: s.start)
            let linked: [UUID] = facts.contracts.filter { (c: ContractFact) -> Bool in
                if !c.placeIDs.contains(place) || calendar.startOfDay(for: c.start) > day { return false }
                if let end = c.end, calendar.startOfDay(for: end) < day { return false }
                return true
            }.compactMap { $0.employerID }
            if Set(linked).count == 1 { return linked.first }
        }
        if let e = ShiftChain.slot(for: s, in: facts.shifts.filter { $0.employerID != nil }, now: now)?.employerID { return e }
        return facts.employers.count == 1 ? facts.employers.first?.id : nil
    }

    static func rate(employer: UUID?, on date: Date, facts: AppFacts, calendar: Calendar) -> Double? {
        let day: Date = calendar.startOfDay(for: date)
        let contract: ContractFact? = facts.contracts.filter { (c: ContractFact) -> Bool in
            if c.employerID != employer || calendar.startOfDay(for: c.start) > day { return false }
            if let end = c.end, calendar.startOfDay(for: end) < day { return false }
            return true
        }.max(by: { $0.start < $1.start })
        guard let c = contract else { return nil }
        return facts.hourlyGross(on: date, contract: c)
    }

    /// Heures et brut estimé par employeur dans l'intervalle. Le non rattaché a l'id nil.
    static func totals(facts: AppFacts, placeMemory: [UUID: UUID], in interval: DateInterval, now: Date, calendar: Calendar) -> [CTEmployerTotal] {
        var seconds: [UUID?: Int] = [:]
        var gross: [UUID?: Double] = [:]
        var missing: Set<UUID?> = []
        var own: [UUID: [SessionFact]] = [:]
        let monday: Date = PayRules.weekStart(of: interval.start, calendar: calendar)
        let wide: DateInterval = DateInterval(start: min(monday, interval.start), end: interval.end)
        if facts.payRules != .none {
            for s in workSessions(facts) where s.overlaps(wide, now: now) {
                guard let id = employerID(of: s, facts: facts, placeMemory: placeMemory, now: now, calendar: calendar) else { continue }
                // Ce total compte aussi ce qui reste à confirmer.
                var counted: SessionFact = s
                counted.isConfirmed = true
                own[id, default: []].append(counted)
            }
        }
        for s in workSessions(facts) where s.overlaps(interval, now: now) {
            let employer: UUID? = employerID(of: s, facts: facts, placeMemory: placeMemory, now: now, calendar: calendar)
            let done: Int = s.countedSeconds(in: interval, base: facts.base, now: now, calendar: calendar)
            seconds[employer, default: 0] += done
            if employer != nil, let r = rate(employer: employer, on: s.start, facts: facts, calendar: calendar) {
                gross[employer, default: 0] += Double(done) / 3600 * r
            } else {
                missing.insert(employer)
            }
        }
        // Dimanche, nuit, férié et heures en plus, comme dans Paie.
        for (id, sessions) in own where gross[id] != nil {
            guard let contract = facts.contracts.last(where: { $0.employerID == id && $0.start < interval.end }) else { continue }
            gross[id, default: 0] += facts.majoration(facts.payIntervals(sessions, in: interval, now: now, calendar: calendar), contract: contract,
                                                      from: interval.start, to: interval.end, calendar: calendar)
        }
        let rows: [CTEmployerTotal] = seconds.map { (key: UUID?, value: Int) -> CTEmployerTotal in
            let name: String = facts.employers.first(where: { $0.id == key })?.name ?? "Non rattaché"
            return CTEmployerTotal(id: key, name: name, minutes: value / 60, gross: gross[key], grossIsPartial: missing.contains(key))
        }
        return rows.sorted { $0.minutes != $1.minutes ? $0.minutes > $1.minutes : $0.name < $1.name }
    }

    /// Chevauchements entre sessions de taf, et entre créneaux de taf prévus, qui finissent après `since`.
    static func overlaps(facts: AppFacts, since: Date, now: Date, calendar: Calendar = Calendar.current) -> [CTOverlap] {
        let done: [CTWorkSpan] = workSessions(facts).map { CTWorkSpan(start: $0.start, end: $0.end ?? now, id: $0.id) }
        let planned: [CTWorkSpan] = facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.activity == .work }.map { CTWorkSpan(start: $0.start, end: $0.end) }
        return pairs(done, since: since, planned: false) + pairs(planned, since: since, planned: true)
    }

    private static func pairs(_ spans: [CTWorkSpan], since: Date, planned: Bool) -> [CTOverlap] {
        let sorted: [CTWorkSpan] = spans.filter { $0.end > since }.sorted { $0.start < $1.start }
        var result: [CTOverlap] = []
        for i in sorted.indices {
            var j: Int = i + 1
            while j < sorted.count && sorted[j].start < sorted[i].end {
                let end: Date = min(sorted[i].end, sorted[j].end)
                let m: Int = Int(end.timeIntervalSince(sorted[j].start)) / 60
                if m > 0 {
                    let id: String = "\(planned ? "p" : "s")-\(i)-\(j)-\(Int(sorted[j].start.timeIntervalSince1970))"
                    result.append(CTOverlap(id: id, start: sorted[j].start, minutes: m, planned: planned, sessionID: sorted[j].id))
                }
                j += 1
            }
        }
        return result
    }

    // MARK: Repos

    /// Sessions faites, plus les créneaux prévus pas encore finis et sans session, congés mis à part.
    static func spans(facts: AppFacts, now: Date, calendar: Calendar) -> [CTWorkSpan] {
        let done: [CTWorkSpan] = workSessions(facts).map { CTWorkSpan(start: $0.start, end: $0.end ?? now, unpaid: $0.unpaid) }
        let planned: [CTWorkSpan] = facts.shifts.filter { (shift: ShiftFact) -> Bool in
            // Un créneau en cours sans pointage est bien un jour de taf.
            if shift.activity != .work || shift.end <= now { return false }
            if shift.start <= now && done.contains(where: { $0.end > shift.start && $0.start < shift.end }) { return false }
            return !PlanningWeekRules.isOnLeave(shift, leaves: facts.leaves, calendar: calendar)
        }.map { CTWorkSpan(start: $0.start, end: $0.end) }
        return (done + planned).sorted { $0.start < $1.start }
    }

    static func workedDays(_ spans: [CTWorkSpan], calendar: Calendar) -> Set<Date> {
        return Set(spans.map { calendar.startOfDay(for: $0.start) })
    }

    /// Un maillon de la chaîne : semaine passée, celle-ci, la suivante.
    struct ChainDay: Identifiable, Equatable {
        var id: Date { return day }
        let day: Date
        let isWorked: Bool
        let isToday: Bool
        let isAhead: Bool
        /// Accroché à la veille, elle aussi travaillée.
        let holdsPrevious: Bool
        /// Septième jour d'affilée ou plus.
        let isLong: Bool
    }

    static func chain(_ days: Set<Date>, now: Date, calendar: Calendar) -> [[ChainDay]] {
        let today: Date = calendar.startOfDay(for: now)
        let monday: Date = FactPeriods.week(now, calendar: calendar).start
        func day(_ offset: Int) -> Date { return calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: monday) ?? monday) }
        return (-1...1).map { (week: Int) -> [ChainDay] in
            (0..<7).map { (index: Int) -> ChainDay in
                let date: Date = day(week * 7 + index)
                let isWorked: Bool = days.contains(date)
                return ChainDay(day: date, isWorked: isWorked, isToday: date == today, isAhead: date > today,
                                holdsPrevious: isWorked && days.contains(day(week * 7 + index - 1)),
                                isLong: isWorked && streak(around: date, days: days, calendar: calendar) > ContratLaw.maxWorkDaysPerCalendarWeek)
            }
        }
    }

    /// Jours travaillés d'affilée qui passent par `day` ou finissent la veille de `day`, prévu compris.
    static func streak(around day: Date, days: Set<Date>, calendar: Calendar) -> Int {
        var anchor: Date = calendar.startOfDay(for: day)
        if !days.contains(anchor) {
            anchor = calendar.date(byAdding: .day, value: -1, to: anchor) ?? anchor
        }
        if !days.contains(anchor) { return 0 }
        var count: Int = 1
        for step in [-1, 1] {
            var cursor: Date = anchor
            while let next = calendar.date(byAdding: .day, value: step, to: cursor), days.contains(next) {
                count += 1
                cursor = next
            }
        }
        return count
    }

    static func longestStreak(days: Set<Date>, calendar: Calendar) -> Int {
        var best: Int = 0
        var current: Int = 0
        var previous: Date? = nil
        for d in days.sorted() {
            if let p = previous, calendar.date(byAdding: .day, value: 1, to: p) == d {
                current += 1
            } else {
                current = 1
            }
            best = max(best, current)
            previous = d
        }
        return best
    }

    /// Reprises trop rapprochées : écart entre deux journées différentes sous le minimum.
    static func shortRests(_ spans: [CTWorkSpan], minimumMinutes: Int, calendar: Calendar) -> [(restart: Date, minutes: Int)] {
        var result: [(restart: Date, minutes: Int)] = []
        var lastStart: Date? = nil
        var lastEnd: Date? = nil
        for span in spans.sorted(by: { $0.start < $1.start }) {
            if let s = lastStart, let e = lastEnd, !calendar.isDate(s, inSameDayAs: span.start) {
                let gap: Int = Int(span.start.timeIntervalSince(e)) / 60
                if gap >= 0 && gap < minimumMinutes { result.append((restart: span.start, minutes: gap)) }
            }
            lastStart = span.start
            lastEnd = max(lastEnd ?? span.end, span.end)
        }
        return result
    }

    // MARK: Âge

    /// Écarts constatés avec les règles de la tranche d'âge, sur les spans donnés.
    static func ageAlerts(_ spans: [CTWorkSpan], band: ContratAgeBand, calendar: Calendar) -> [String] {
        var alerts: [String] = []
        var perDay: [Date: Int] = [:]
        var perWeek: [Date: Int] = [:]
        for span in spans {
            let m: Int = span.minutes
            perDay[calendar.startOfDay(for: span.start), default: 0] += m
            perWeek[FactPeriods.week(span.start, calendar: calendar).start, default: 0] += m
        }
        for (day, m) in perDay.sorted(by: { $0.key < $1.key }) where m > band.dailyMaxMinutes {
            alerts.append("\(Formatting.dayTitle(day, calendar: calendar)) : \(Formatting.duration(minutes: m)) dans la journée.")
        }
        for (week, m) in perWeek.sorted(by: { $0.key < $1.key }) where m > band.weeklyMaxMinutes {
            alerts.append("Semaine du \(Formatting.dayTitle(week, calendar: calendar)) : \(Formatting.duration(minutes: m)).")
        }
        if let night = band.forbiddenNight {
            for span in spans where touchesNight(span, from: night.from, to: night.to, calendar: calendar) {
                alerts.append("\(Formatting.dayTitle(span.start, calendar: calendar)) : du travail entre \(night.from) h et \(night.to) h.")
            }
        }
        for span in spans where span.blocks.contains(where: { Int($0.duration) / 60 > band.pauseAfterMinutes }) {
            alerts.append("\(Formatting.dayTitle(span.start, calendar: calendar)) : plus de \(Formatting.duration(minutes: band.pauseAfterMinutes)) d'un bloc, vérifie que tu as eu ta pause.")
        }
        return alerts
    }

    /// La plus longue journée, la plus grosse semaine et le plus petit repos entre deux journées.
    struct AgeLoad: Equatable {
        var day: Int = 0
        var week: Int = 0
        var rest: Int? = nil
    }

    static func ageLoad(_ spans: [CTWorkSpan], calendar: Calendar) -> AgeLoad {
        var perDay: [Date: Int] = [:]
        var perWeek: [Date: Int] = [:]
        for span in spans {
            let m: Int = span.minutes
            perDay[calendar.startOfDay(for: span.start), default: 0] += m
            perWeek[FactPeriods.week(span.start, calendar: calendar).start, default: 0] += m
        }
        let sorted: [CTWorkSpan] = spans.sorted { $0.start < $1.start }
        let rests: [Int] = zip(sorted, sorted.dropFirst()).compactMap { (a: CTWorkSpan, b: CTWorkSpan) -> Int? in
            if calendar.isDate(a.start, inSameDayAs: b.start) { return nil }
            return max(0, Int(b.start.timeIntervalSince(a.end)) / 60)
        }
        return AgeLoad(day: perDay.values.max() ?? 0, week: perWeek.values.max() ?? 0, rest: rests.min())
    }

    /// Vrai si le span recouvre la plage de nuit `from` h à `to` h (qui passe minuit).
    /// Une seule lecture du calendrier : la question se pose pour chaque session de l'année.
    static func touchesNight(_ span: CTWorkSpan, from: Int, to: Int, calendar: Calendar) -> Bool {
        let c: DateComponents = calendar.dateComponents([.hour, .minute, .second], from: span.start)
        let start: Int = (c.hour ?? 0) * 3600 + (c.minute ?? 0) * 60 + (c.second ?? 0)
        if span.end > span.start && (start < to * 3600 || start >= from * 3600) { return true }
        // Le changement d'heure a lieu la nuit : une fois `to` passé, la journée dure ce qu'elle doit durer.
        return Double(start) + span.end.timeIntervalSince(span.start) > Double(from * 3600)
    }

    // MARK: Compteurs

    struct Counters: Equatable {
        var sundays: Int = 0
        var holidays: Int = 0
        var evenings: Int = 0
        var nights: Int = 0
        var weekends: Int = 0
        var longestStreak: Int = 0
    }

    /// Compteurs sur les sessions de taf commencées dans l'intervalle. Un jour compte une seule fois.
    static func counters(facts: AppFacts, in interval: DateInterval, eveningHour: Int, now: Date, calendar: Calendar) -> Counters {
        var sundays: Set<Date> = []
        var holidays: Set<Date> = []
        var evenings: Set<Date> = []
        var nights: Set<Date> = []
        var weekends: Set<Date> = []
        var days: Set<Date> = []
        var feasts: [Int: Set<Int>] = [:]
        for s in workSessions(facts) where s.start >= interval.start && s.start < interval.end {
            let day: Date = calendar.startOfDay(for: s.start)
            let end: Date = s.end ?? now
            let parts: DateComponents = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
            days.insert(day)
            if parts.weekday == 1 { sundays.insert(day) }
            if parts.weekday == 1 || parts.weekday == 7 { weekends.insert(FactPeriods.week(day, calendar: calendar).start) }
            let year: Int = parts.year ?? 0
            let known: Set<Int> = feasts[year] ?? Set(FrenchHolidays.keys(year: year, calendar: calendar))
            feasts[year] = known
            if known.contains((parts.month ?? 0) * 100 + (parts.day ?? 0)) {
                holidays.insert(day)
            }
            if let limit = calendar.date(bySettingHour: eveningHour, minute: 0, second: 0, of: day), end > limit { evenings.insert(day) }
            if touchesNight(CTWorkSpan(start: s.start, end: end), from: 22, to: 6, calendar: calendar) { nights.insert(day) }
        }
        return Counters(sundays: sundays.count, holidays: holidays.count, evenings: evenings.count, nights: nights.count,
                        weekends: weekends.count, longestStreak: longestStreak(days: days, calendar: calendar))
    }

    /// Les mêmes compteurs, mois par mois, de janvier à décembre.
    static func monthly(facts: AppFacts, year: DateInterval, eveningHour: Int, now: Date, calendar: Calendar) -> [Counters] {
        var work: AppFacts = facts
        work.sessions = workSessions(facts)
        return (0..<12).map { (index: Int) -> Counters in
            counters(facts: work, in: FactPeriods.month(year.start, calendar: calendar, offset: index), eveningHour: eveningHour, now: now, calendar: calendar)
        }
    }

    // MARK: Déplacements entre sites

    struct Transfer: Identifiable, Equatable {
        let id: String
        let day: Date
        let fromPlace: UUID
        let toPlace: UUID
        let minutes: Int
        /// Distance à vol d'oiseau, en kilomètres.
        let kilometers: Double
    }

    static func transfers(facts: AppFacts, in interval: DateInterval, maxGapMinutes: Int, calendar: Calendar) -> [Transfer] {
        let work: [SessionFact] = workSessions(facts).filter { $0.start >= interval.start && $0.start < interval.end }
        var result: [Transfer] = []
        for (a, b) in zip(work, work.dropFirst()) {
            guard let from = a.placeID, let to = b.placeID, from != to, let end = a.end,
                  calendar.isDate(a.start, inSameDayAs: b.start) else { continue }
            let gap: Int = Int(b.start.timeIntervalSince(end)) / 60
            if gap < 0 || gap > maxGapMinutes { continue }
            var km: Double = 0
            if let p = facts.place(from), let q = facts.place(to) {
                km = distanceKm(p.latitude, p.longitude, q.latitude, q.longitude)
            }
            result.append(Transfer(id: b.id.uuidString, day: calendar.startOfDay(for: a.start), fromPlace: from, toPlace: to,
                                   minutes: gap, kilometers: km))
        }
        return result
    }

    /// Les trajets d'une même paire de lieux, aller et retour ensemble.
    struct Road: Identifiable, Equatable {
        let from: UUID
        let to: UUID
        let count: Int
        let averageMinutes: Int
        let kilometers: Double
        var id: String { return from.uuidString + to.uuidString }
    }

    static func roads(_ trips: [Transfer]) -> [Road] {
        let groups: [Set<UUID>: [Transfer]] = Dictionary(grouping: trips) { Set([$0.fromPlace, $0.toPlace]) }
        let all: [Road] = groups.values.compactMap { (list: [Transfer]) -> Road? in
            guard let first = list.first else { return nil }
            let total: Int = list.reduce(0) { $0 + $1.minutes }
            return Road(from: first.fromPlace, to: first.toPlace, count: list.count, averageMinutes: total / list.count, kilometers: first.kilometers)
        }
        return all.sorted { $0.count == $1.count ? $0.id < $1.id : $0.count > $1.count }
    }

    static func distanceKm(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let rad: Double = Double.pi / 180
        let dLat: Double = (lat2 - lat1) * rad
        let dLon: Double = (lon2 - lon1) * rad
        let a: Double = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * rad) * cos(lat2 * rad) * sin(dLon / 2) * sin(dLon / 2)
        return 6371 * 2 * atan2(sqrt(a), sqrt(max(0, 1 - a)))
    }
}

// MARK: Temps annexes

struct CTExtraEntry: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var sessionID: UUID? = nil
    var date: Date
    var label: String
    var minutes: Int
    /// "yes", "no" ou "unknown" (à renseigner).
    var paid: String = "unknown"
}

/// Une fin plus tard que prévu, pas encore notée.
struct CTOverrun: Identifiable, Equatable {
    let session: SessionFact
    let minutes: Int
    var id: UUID { return session.id }

    /// Les plus récentes d'abord. Au-delà de deux semaines, plus personne ne s'en souvient.
    static func find(facts: AppFacts, entries: [CTExtraEntry], now: Date, days: Int = 14, limit: Int = 4, calendar: Calendar) -> [CTOverrun] {
        let from: Date = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now)) ?? now
        let noted: Set<UUID> = Set(entries.compactMap { $0.sessionID })
        let recent: [SessionFact] = ContratWork.workSessions(facts).filter { $0.start >= from && $0.end != nil && !noted.contains($0.id) }
        let found: [CTOverrun] = recent.sorted { $0.start > $1.start }.compactMap { (s: SessionFact) -> CTOverrun? in
            return ContratWork.overrunMinutes(s, shifts: facts.shifts).map { CTOverrun(session: s, minutes: $0) }
        }
        return Array(found.prefix(limit))
    }
}

struct CTExtraSummary: Equatable {
    var total: Int = 0
    var paid: Int = 0
    var unpaid: Int = 0
    var unknown: Int = 0

    static func of(_ entries: [CTExtraEntry], in interval: DateInterval) -> CTExtraSummary {
        var s: CTExtraSummary = CTExtraSummary()
        for e in entries where e.date >= interval.start && e.date < interval.end {
            s.total += e.minutes
            switch e.paid {
            case "yes": s.paid += e.minutes
            case "no": s.unpaid += e.minutes
            default: s.unknown += e.minutes
            }
        }
        return s
    }
}
