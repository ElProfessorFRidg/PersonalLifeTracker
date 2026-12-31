import Foundation

/// Un arrêt : ce que la Sécu verse, et avant quand l'envoyer. Pur, en brut.
/// Service-public F3053, F303 et F175, relus le 26 décembre 2026. Jusqu'à six mois d'arrêt ; un stage n'est pas un salaire.
struct SickPay: Equatable {
    static let source: ContratSource = ContratSource(title: "Arrêt maladie (service-public F3053)",
                                                     url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F3053")
    static let accidentSource: ContratSource = ContratSource(title: "Accident du travail (service-public F175)",
                                                             url: "https://www.service-public.gouv.fr/particuliers/vosdroits/F175")
    /// Le salaire d'un jour retenu au plus après un accident : 0,834 % du plafond annuel, 0,226 % depuis le 1er novembre 2026 (décret 2026-909).
    static let accidentLimits: [(year: Int, month: Int, cents: Int)] = [(2027, 1, 11_051), (2026, 11, 10_862), (0, 1, 40_082)]
    static let neededMinutes: Int = 150 * 60
    static let waitingDays: Int = 3

    let dayCount: Int
    /// Jours de l'arrêt payés, une fois les trois premiers passés.
    let paidDays: Int
    let dayCents: Int
    /// Travaillées avant l'arrêt : trois mois civils ou 90 jours, le mieux des deux.
    let workedMinutes: Int
    /// Ce qui était prévu au planning pendant l'arrêt.
    let lostMinutes: Int
    let lostCents: Int
    /// Dernier jour pour l'envoyer.
    let sendBy: Date
    /// Un an chez le même employeur et plus de sept jours d'arrêt : il complète.
    let hasTopUp: Bool
    /// Un accident du taf : payé dès le premier jour, sans heures à avoir faites.
    var isAccident: Bool = false
    /// Les jours après le 28e, mieux payés.
    var lateDays: Int = 0
    var lateCents: Int = 0

    var totalCents: Int { return (paidDays - lateDays) * dayCents + lateDays * lateCents }
    var hasHours: Bool { return workedMinutes >= SickPay.neededMinutes }

    /// Nil sans contrat, ou pour un stage.
    static func of(from first: Date, to last: Date, isAccident: Bool = false, facts: AppFacts, job: ArgentJob, config: ArgentConfig, now: Date, calendar: Calendar) -> SickPay? {
        guard let contract = job.contract, contract.kind != .stage else { return nil }
        let start: Date = calendar.startOfDay(for: first)
        let end: Date = max(start, calendar.startOfDay(for: last))
        func gap(_ a: Date, _ b: Date) -> Int { return calendar.dateComponents([.day], from: a, to: b).day ?? 0 }
        if isAccident {
            return accident(from: start, to: end, days: gap(start, end) + 1, contract: contract, facts: facts, job: job, config: config, now: now, calendar: calendar)
        }
        // Une reprise de deux jours au plus entre deux arrêts : la suite du même, sans trois nouveaux jours.
        var opening: Date = start
        var before: Int = 0
        for one in facts.leaves.filter({ $0.kind == LeaveKindChoice.sick.rawValue && $0.endDay < start }).sorted(by: { $0.startDay > $1.startDay }) {
            let (from, to): (Date, Date) = (calendar.startOfDay(for: one.startDay), calendar.startOfDay(for: one.endDay))
            if gap(to, opening) > 3 { break }
            before += gap(from, to) + 1
            opening = from
        }
        let days: Int = gap(start, end) + 1
        let month: Date = ArgentPeriod.monthStart(opening, calendar: calendar)
        let missed: (minutes: Int, cents: Int) = lost(facts, job: job, from: start, to: end, calendar: calendar)
        return SickPay(dayCount: days, paidDays: max(0, days - max(0, waitingDays - before)),
                       dayCents: dayCents(month: month, contract: contract, job: job, config: config, base: facts.base, now: now, calendar: calendar),
                       workedMinutes: worked(facts, contract: contract, before: opening, month: month, now: now, calendar: calendar),
                       lostMinutes: missed.minutes,
                       lostCents: missed.cents,
                       sendBy: ArgentPeriod.addDays(2, to: start, calendar: calendar),
                       hasTopUp: days > 7 && (calendar.date(byAdding: .year, value: 1, to: JobHistory.whole(contract, in: facts.contracts, calendar: calendar).start).map { $0 <= start } ?? false))
    }

    /// Le brut du mois d'avant divisé par 30,42 : 60 % pendant 28 jours, puis 80 %, jamais plus que le net d'une journée.
    /// La journée de l'accident reste payée par l'employeur.
    private static func accident(from start: Date, to end: Date, days: Int, contract: ContractFact, facts: AppFacts, job: ArgentJob, config: ArgentConfig,
                                 now: Date, calendar: Calendar) -> SickPay {
        let from: Date = ArgentPeriod.addMonths(-1, to: ArgentPeriod.monthStart(start, calendar: calendar), calendar: calendar)
        let period: DateInterval = DateInterval(start: from, end: ArgentPeriod.addMonths(1, to: from, calendar: calendar))
        let first: Date? = job.sessions.map { $0.start }.min()
        let rate: Decimal = job.rate(on: start, calendar: calendar) ?? 0
        let gross: Int
        if contract.start > from {
            // Arrivé en cours de mois : un mois entier de contrat.
            gross = PayMath.roundedCents(PayMath.decimal(contract.weeklyHours) * 52 / 12 * rate)
        } else {
            let known: Int = ArgentMonthlyPay.estimate(job: job, config: config, base: facts.base, interval: period, now: now, calendar: calendar).grossCents
            let before: Int = config.isMonthly ? 0 : untracked(contract, from: period.start, to: period.end, first: first, calendar: calendar)
            gross = known + PayMath.roundedCents(Decimal(before) * rate / 60)
        }
        let c: DateComponents = calendar.dateComponents([.year, .month], from: start)
        let now12: Int = (c.year ?? 0) * 12 + (c.month ?? 1)
        let limit: Int = accidentLimits.first { $0.year * 12 + $0.month <= now12 }?.cents ?? Int.max
        let day: Int = PayMath.roundedCents(Decimal(gross) / 3_042)
        func part(_ percent: Int) -> Int {
            return min(PayMath.roundedCents(Decimal(min(day, limit) * percent) / 10_000), PayMath.roundedCents(Decimal(day * 79) / 10_000))
        }
        let isWorkedFirst: Bool = facts.sessions.contains { $0.activity == .work && calendar.isDate($0.start, inSameDayAs: start) }
        let paid: Int = max(0, days - (isWorkedFirst ? 1 : 0))
        let missed: (minutes: Int, cents: Int) = lost(facts, job: job, from: start, to: end, calendar: calendar)
        return SickPay(dayCount: days, paidDays: paid, dayCents: part(60), workedMinutes: 0, lostMinutes: missed.minutes, lostCents: missed.cents,
                       sendBy: ArgentPeriod.addDays(1, to: start, calendar: calendar),
                       hasTopUp: calendar.date(byAdding: .year, value: 1, to: JobHistory.whole(contract, in: facts.contracts, calendar: calendar).start).map { $0 <= start } ?? false,
                       isAccident: true, lateDays: max(0, paid - 28), lateCents: part(80))
    }

    /// Tes heures de contrat entre deux dates, là où l'app ne te suivait pas encore.
    private static func untracked(_ contract: ContractFact, from: Date, to: Date, first: Date?, calendar: Calendar) -> Int {
        let start: Date = max(from, calendar.startOfDay(for: contract.start))
        let end: Date = min(to, first.map { calendar.startOfDay(for: $0) } ?? to)
        guard end > start else { return 0 }
        return Int((end.timeIntervalSince(start) / 604_800 * contract.weeklyHours * 60).rounded())
    }

    /// La moitié du salaire d'un jour : trois mois de brut divisés par 91,25. Chaque mois s'arrête à 1,4 SMIC.
    private static func dayCents(month: Date, contract: ContractFact, job: ArgentJob, config: ArgentConfig, base: CalculationBase, now: Date,
                                 calendar: Calendar) -> Int {
        let first: Date? = job.sessions.map { $0.start }.min()
        let eve: Date = ArgentPeriod.addDays(-1, to: month, calendar: calendar)
        let limit: Int = SmicReference.hourlyGross(on: eve, calendar: calendar).map { (smic: Decimal) -> Int in
            PayMath.roundedCents(Decimal(PayMath.roundedCents(smic * 35 * 52 / 12)) / 100 * 14 / 10)
        } ?? Int.max
        let gross: Int = (1...3).reduce(0) { (sum: Int, back: Int) -> Int in
            let from: Date = ArgentPeriod.addMonths(-back, to: month, calendar: calendar)
            let period: DateInterval = DateInterval(start: from, end: ArgentPeriod.addMonths(1, to: from, calendar: calendar))
            let known: Int = ArgentMonthlyPay.estimate(job: job, config: config, base: base, interval: period, now: now, calendar: calendar).grossCents
            // Un mois payé en fixe est déjà entier.
            let before: Int = config.isMonthly ? 0 : untracked(contract, from: period.start, to: period.end, first: first, calendar: calendar)
            let rate: Decimal = job.rate(on: period.start, calendar: calendar) ?? 0
            return sum + min(limit, known + PayMath.roundedCents(Decimal(before) * rate / 60))
        }
        return PayMath.roundedCents(Decimal(gross) / 9_125 / 2)
    }

    /// Tous tes jobs comptent.
    private static func worked(_ facts: AppFacts, contract: ContractFact, before opening: Date, month: Date, now: Date, calendar: Calendar) -> Int {
        let civil: Date = ArgentPeriod.addMonths(-3, to: month, calendar: calendar)
        let ninety: Date = ArgentPeriod.addDays(-90, to: opening, calendar: calendar)
        let first: Date? = facts.sessions.first(where: { $0.activity == .work })?.start
        var a: Int = untracked(contract, from: civil, to: month, first: first, calendar: calendar)
        var b: Int = untracked(contract, from: ninety, to: opening, first: first, calendar: calendar)
        for s in facts.sessions where s.activity == .work && s.isConfirmed && s.end != nil && s.start < opening && s.start >= min(civil, ninety) {
            let minutes: Int = s.countedMinutes(base: facts.base, now: now, calendar: calendar)
            if s.start >= civil && s.start < month { a += minutes }
            if s.start >= ninety { b += minutes }
        }
        return max(a, b)
    }

    private static func lost(_ facts: AppFacts, job: ArgentJob, from start: Date, to end: Date, calendar: Calendar) -> (minutes: Int, cents: Int) {
        let missed: [ShiftFact] = (job.shifts + job.unpaidLeave).filter { PlanningRules.leaveCovers(day: $0.start, startDay: start, endDay: end, calendar: calendar) }
        let minutes: Int = missed.reduce(0) { $0 + $1.minutes }
        let rate: Decimal = job.rate(on: start, calendar: calendar) ?? 0
        return (minutes, PayMath.roundedCents(Decimal(minutes) * rate / 60))
    }

    /// Les deux premiers jours : l'arrêt part sous 48 heures, un accident se dit sous 24 heures.
    static func nudge(_ facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        let today: Date = calendar.startOfDay(for: now)
        guard let one = facts.leaves.filter({ $0.isIllness && $0.startDay <= now }).max(by: { $0.startDay < $1.startDay }) else { return nil }
        let limit: Date = ArgentPeriod.addDays(2, to: calendar.startOfDay(for: one.startDay), calendar: calendar)
        if today > limit { return nil }
        if one.kind == LeaveKindChoice.accident.rawValue {
            if today == limit { return nil }
            return ModuleNudge(id: "leave-accident-\(Int(one.startDay.timeIntervalSince1970))", moduleID: "work_messages", priority: 90, symbol: "bandage.fill",
                               title: "Accident : ton taf est prévenu ?", message: "Dans les 24 h, le message est prêt")
        }
        let day: String = today == limit ? "aujourd'hui" : "avant \(DonneesText.dayTitle(limit, calendar: calendar).lowercased())"
        return ModuleNudge(id: "leave-sick-\(Int(one.startDay.timeIntervalSince1970))", moduleID: "leave", priority: 88, symbol: "cross.case.fill",
                           title: "Envoie ton arrêt \(day)", message: "À la Sécu et au taf, sous 48 h")
    }
}
