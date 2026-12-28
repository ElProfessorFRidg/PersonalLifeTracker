import Foundation

// Photographie en lecture seule des données de l'app, en valeurs simples. Toute la logique des modules travaille dessus :
// pas de SwiftData ici, donc testable avec des valeurs écrites à la main.

struct SessionFact: Identifiable, Equatable {
    var id: UUID = UUID()
    var activity: ActivityType = .work
    var start: Date
    var end: Date?
    var chosenStart: Date? = nil
    var chosenEnd: Date? = nil
    var source: SessionSource = .manual
    var isConfirmed: Bool = true
    var note: String = ""
    var placeID: UUID? = nil
    var placeName: String? = nil
    /// Pauses non payées, retirées des minutes comptées.
    var unpaid: [BreakInterval] = []
    /// Début ou fin entre deux quarts d'heure, pas encore tranché.
    var hasDoubt: Bool = false

    var isRunning: Bool { return end == nil }

    /// Minutes réelles (une session en cours compte jusqu'à `now`), jamais négatives.
    func exactMinutes(now: Date) -> Int {
        return max(0, Int((end ?? now).timeIntervalSince(start)) / 60)
    }

    /// Minutes retenues selon la base de calcul (13.1). Session en cours ou doute non levé : durée exacte.
    func countedMinutes(base: CalculationBase, now: Date, calendar: Calendar) -> Int {
        return countedSeconds(base: base, now: now, calendar: calendar) / 60
    }

    /// La même chose à la seconde : une somme n'additionne pas des arrondis.
    func countedSeconds(base: CalculationBase, now: Date, calendar: Calendar) -> Int {
        return SessionDurations.worked(base: base, start: start, end: end, chosenStart: chosenStart, chosenEnd: chosenEnd,
                                       unpaid: unpaid, now: now, calendar: calendar).seconds
    }

    /// La part faite dans cette période : une nuit se partage à minuit, comme dans Statistiques et Paie.
    func countedSeconds(in interval: DateInterval, base: CalculationBase, now: Date, calendar: Calendar) -> Int {
        if !overlaps(interval, now: now) { return 0 }
        return SessionDurations.worked(base: base, start: start, end: end, chosenStart: chosenStart, chosenEnd: chosenEnd,
                                       unpaid: unpaid, within: interval, now: now, calendar: calendar).seconds
    }

    /// Pour les listes (`SessionRules`). Tant qu'elle tourne, une session n'a pas d'heure à choisir.
    var listItem: SessionListItem {
        return SessionListItem(id: id, start: start, end: end, activity: activity, isConfirmed: isConfirmed, hasUnresolvedDoubt: end != nil && hasDoubt)
    }

    func overlaps(_ interval: DateInterval, now: Date) -> Bool {
        return start < interval.end && (end ?? now) > interval.start
    }
}

struct PlaceFact: Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var type: PlaceType = .taf
    var latitude: Double = 0
    var longitude: Double = 0
    var radius: Double = 100
    var address: String = ""
}

struct ShiftFact: Identifiable, Equatable {
    var id: UUID = UUID()
    var start: Date
    var end: Date
    var activity: ActivityType = .work
    var placeID: UUID? = nil
    var employerID: UUID? = nil
    var source: String = "manual"
    var note: String = ""
    var createdAt: Date = Date(timeIntervalSince1970: 0)

    var minutes: Int { return max(0, Int(end.timeIntervalSince(start)) / 60) }

    /// Ce qui reste à faire : tout le créneau s'il est à venir, la fin seulement s'il a commencé. Une seule règle, partout.
    func minutesLeft(_ now: Date) -> Int { return max(0, Int(end.timeIntervalSince(max(start, now))) / 60) }
}

struct EmployerFact: Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var conventionID: String? = nil
}

struct ContractFact: Identifiable, Equatable {
    var id: UUID = UUID()
    var kind: ContractKind = .cdi
    var start: Date
    var end: Date? = nil
    var weeklyHours: Double = 0
    var hourlyGross: Double? = nil
    var trialEnd: Date? = nil
    var employerID: UUID? = nil
    var employerName: String? = nil
    var placeIDs: [UUID] = []
    /// La somme de plusieurs jobs (`weekContract`), jamais un vrai contrat.
    var isSum: Bool = false
}

struct RateFact: Equatable {
    var contractID: UUID
    var effective: Date
    var hourlyGross: Double
}

struct LeaveFact: Identifiable, Equatable {
    var id: UUID = UUID()
    var startDay: Date
    var endDay: Date
    /// paid, unpaid, sick, accident, holiday, family, other
    var kind: String = "paid"
    var employerID: UUID? = nil
    var note: String = ""

    var isPaid: Bool { return LeaveKindChoice.from(raw: kind).isPaid }
    var isVacation: Bool { return LeaveKindChoice.from(raw: kind).isVacation }

    /// Maladie ou accident : un arrêt, pas une pause.
    var isIllness: Bool { return LeaveKindChoice.from(raw: kind).isIllness }
    var isDelicate: Bool { return LeaveKindChoice.from(raw: kind).isDelicate }
}

struct AppFacts: Equatable {
    /// Toujours triées de la plus ancienne à la plus récente.
    var sessions: [SessionFact] = []
    var places: [PlaceFact] = []
    /// Toujours triés du plus ancien au plus récent.
    var shifts: [ShiftFact] = []
    var employers: [EmployerFact] = []
    var contracts: [ContractFact] = []
    var rates: [RateFact] = []
    var leaves: [LeaveFact] = []
    var base: CalculationBase = .fullHours
    /// Lues seulement quand un montant est demandé (`WorkPay`).
    var payRules: PayRulesSource = .none

    var running: SessionFact? { return sessions.last(where: { $0.isRunning }) }

    /// Les mêmes données, avec les seules sessions confirmées et finies.
    var confirmed: AppFacts {
        var kept: AppFacts = self
        kept.sessions = sessions.filter { $0.isConfirmed && $0.end != nil }
        return kept
    }

    func place(_ id: UUID?) -> PlaceFact? {
        guard let id = id else { return nil }
        return places.first(where: { $0.id == id })
    }

    func sessions(in interval: DateInterval, activity: ActivityType? = nil, now: Date) -> [SessionFact] {
        return sessions.filter { (s: SessionFact) -> Bool in
            return s.overlaps(interval, now: now) && (activity == nil || s.activity == activity)
        }
    }

    /// Minutes faites dans l'intervalle, additionnées à la seconde : le même total que Statistiques et Paie.
    /// Une session à confirmer ne compte pas encore ; `waiting` donne celles-là, et elles seules.
    func minutes(in interval: DateInterval, activity: ActivityType, waiting: Bool = false, now: Date, calendar: Calendar) -> Int {
        return sessions.reduce(0) { (sum: Int, s: SessionFact) -> Int in
            s.activity == activity && s.isConfirmed != waiting ? sum + s.countedSeconds(in: interval, base: base, now: now, calendar: calendar) : sum
        } / 60
    }

    func shifts(in interval: DateInterval, activity: ActivityType? = nil) -> [ShiftFact] {
        return shifts.filter { (s: ShiftFact) -> Bool in
            return s.start < interval.end && s.end > interval.start && (activity == nil || s.activity == activity)
        }
    }

    func nextShift(after date: Date, activity: ActivityType? = nil) -> ShiftFact? {
        return shifts.first(where: { $0.start > date && (activity == nil || $0.activity == activity) })
    }

    /// Contrat en cours ce jour-là (le plus récent s'il y en a plusieurs).
    func contract(on day: Date, calendar: Calendar) -> ContractFact? {
        return contracts(on: day, calendar: calendar).max(by: { $0.start < $1.start })
    }

    /// Celui d'une session ou d'un créneau : l'employeur, sinon le lieu, sinon le plus récent.
    func contract(on day: Date, placeID: UUID?, employerID: UUID? = nil, calendar: Calendar) -> ContractFact? {
        let active: [ContractFact] = contracts(on: day, calendar: calendar)
        if active.count > 1 {
            if let employer = employerID, let found = active.last(where: { $0.employerID == employer }) { return found }
            if let place = placeID, let found = active.last(where: { $0.placeIDs.contains(place) }) { return found }
        }
        return active.max(by: { $0.start < $1.start })
    }

    func contracts(on day: Date, calendar: Calendar) -> [ContractFact] {
        let d: Date = calendar.startOfDay(for: day)
        return contracts
            .filter { (c: ContractFact) -> Bool in
                if calendar.startOfDay(for: c.start) > d { return false }
                guard let end = c.end else { return true }
                return calendar.startOfDay(for: end) >= d
            }
    }

    /// Taux horaire brut connu ce jour-là pour ce contrat : historique des taux, sinon celui du contrat, sinon nil (on n'invente rien).
    func hourlyGross(on day: Date, contract: ContractFact) -> Double? {
        let known: RateFact? = rates
            .filter { $0.contractID == contract.id && $0.effective <= day }
            .max(by: { $0.effective < $1.effective })
        return known?.hourlyGross ?? contract.hourlyGross
    }

    /// Brut estimé du taf fait dans l'intervalle, majorations connues comprises (`payRules`), sans les primes. nil si aucun taux n'est connu.
    func grossEstimate(in interval: DateInterval, now: Date, calendar: Calendar) -> Double? {
        var total: Double = 0
        var found: Bool = false
        // Les jours d'avant dans la même semaine disent où commencent les heures en plus.
        let monday: Date = PayRules.weekStart(of: interval.start, calendar: calendar)
        let wide: DateInterval = DateInterval(start: min(monday, interval.start), end: interval.end)
        var jobs: [UUID: (contract: ContractFact, sessions: [SessionFact])] = [:]
        for s in sessions where s.activity == .work && s.isConfirmed && s.overlaps(wide, now: now) {
            guard let c = contract(on: s.start, placeID: s.placeID, calendar: calendar), let rate = hourlyGross(on: s.start, contract: c) else { continue }
            let key: UUID = c.employerID ?? c.id
            jobs[key] = (contract: c, sessions: (jobs[key]?.sessions ?? []) + [s])
            if !s.overlaps(interval, now: now) { continue }
            found = true
            total += Double(s.countedSeconds(in: interval, base: base, now: now, calendar: calendar)) / 3600 * rate
        }
        if payRules != .none, found {
            let from: Date = calendar.startOfDay(for: interval.start)
            for job in jobs.values {
                total += majoration(payIntervals(job.sessions, in: interval, now: now, calendar: calendar), contract: job.contract,
                                    from: from, to: interval.end, calendar: calendar)
            }
        }
        return found ? total : nil
    }
}

/// Bornes de périodes, semaine du lundi au dimanche.
enum FactPeriods {
    static func day(_ date: Date, calendar: Calendar) -> DateInterval {
        let start: Date = calendar.startOfDay(for: date)
        let end: Date = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return DateInterval(start: start, end: end)
    }

    static func week(_ date: Date, calendar: Calendar, offset: Int = 0) -> DateInterval {
        let today: Date = calendar.startOfDay(for: date)
        let weekday: Int = calendar.component(.weekday, from: today)
        let back: Int = (weekday + 5) % 7
        let start: Date = calendar.date(byAdding: .day, value: offset * 7 - back, to: today) ?? today
        let end: Date = calendar.date(byAdding: .day, value: 7, to: start) ?? start.addingTimeInterval(604_800)
        return DateInterval(start: start, end: end)
    }

    static func month(_ date: Date, calendar: Calendar, offset: Int = 0) -> DateInterval {
        let comps: DateComponents = calendar.dateComponents([.year, .month], from: date)
        let first: Date = calendar.date(from: comps) ?? calendar.startOfDay(for: date)
        let start: Date = calendar.date(byAdding: .month, value: offset, to: first) ?? first
        let end: Date = calendar.date(byAdding: .month, value: 1, to: start) ?? start.addingTimeInterval(2_592_000)
        return DateInterval(start: start, end: end)
    }

    static func year(_ date: Date, calendar: Calendar, offset: Int = 0) -> DateInterval {
        let comps: DateComponents = calendar.dateComponents([.year], from: date)
        let first: Date = calendar.date(from: comps) ?? calendar.startOfDay(for: date)
        let start: Date = calendar.date(byAdding: .year, value: offset, to: first) ?? first
        let end: Date = calendar.date(byAdding: .year, value: 1, to: start) ?? start.addingTimeInterval(31_536_000)
        return DateInterval(start: start, end: end)
    }

    /// Jours (minuit local) contenus dans l'intervalle.
    static func days(in interval: DateInterval, calendar: Calendar) -> [Date] {
        var result: [Date] = []
        var day: Date = calendar.startOfDay(for: interval.start)
        while day < interval.end {
            result.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }
}
