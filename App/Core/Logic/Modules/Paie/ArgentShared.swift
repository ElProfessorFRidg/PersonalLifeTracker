import Foundation

// Socle commun des modules Argent : contrat courant, réglages, estimation sur une période quelconque, périodes de paie.
// Le calcul est celui de la paie (PayRules, PayMath) : rien n'est recalculé autrement. Tout est une estimation.

/// Le contrat suivi : celui en cours aujourd'hui, sinon le dernier commencé, sinon le prochain. Un seul contrat à la fois (voir notes/modules_paie.md).
struct ArgentJob {
    var contract: ContractFact? = nil
    /// Tous ses contrats chez cet employeur, le plus ancien d'abord : les mois d'avant un renouvellement se paient comme les autres.
    var history: [ContractFact] = []
    var employerKey: String = "none"
    var employerName: String = ""
    var rates: [PayRateEntry] = []
    var sessions: [PaySessionInput] = []
    /// Créneaux passés pendant un congé payé : payés, mais pas travaillés.
    var paidLeave: [PaySessionInput] = []
    var shifts: [ShiftFact] = []
    /// Créneaux tombés sur un congé sans solde ou une maladie : ni travaillés, ni payés.
    var unpaidLeave: [ShiftFact] = []
    /// Créneaux payés sans être travaillés : congé payé, férié fermé.
    var absences: Set<UUID> = []
    /// Congés de cet employeur, payés ou non.
    var leaves: [LeaveFact] = []

    /// Tout ce que la paie compte.
    var paid: [PaySessionInput] { return sessions + paidLeave }

    var hasRate: Bool { return !rates.isEmpty }

    /// Le premier jour chez cet employeur.
    var began: Date? { return history.map { $0.start }.min() ?? contract?.start }

    /// Le contrat qui couvre toute une période. Deux contrats de suite aux mêmes heures comptent comme un seul.
    func contract(over interval: DateInterval, calendar: Calendar) -> ContractFact? {
        func covers(_ one: ContractFact) -> Bool { return ArgentMonthlyPay.coversWhole(interval, start: one.start, end: one.end, calendar: calendar) }
        guard let contract = contract else { return nil }
        if covers(contract) { return contract }
        if let found = history.last(where: { covers($0) }) { return found }
        let inside: [ContractFact] = history.filter { $0.start < interval.end && ($0.end.map { $0 >= interval.start } ?? true) }
        guard let first = inside.first, inside.allSatisfy({ $0.weeklyHours == first.weeklyHours }) else { return nil }
        let whole: ContractFact = JobHistory.whole(first, in: history, calendar: calendar)
        return covers(whole) ? whole : nil
    }

    /// `followed` : le contrat voulu, sinon celui en cours.
    static func from(facts: AppFacts, now: Date, calendar: Calendar, followed: ContractFact? = nil) -> ArgentJob {
        var job: ArgentJob = ArgentJob()
        let spans: [ContractSpan] = facts.contracts.map { ContractSpan(id: $0.id, start: $0.start, end: $0.end) }
        job.contract = followed ?? ContractRules.followedIndex(in: spans, at: now, calendar: calendar).map { facts.contracts[$0] }
        for s in facts.sessions where s.activity == .work {
            if let c = job.contract, !ArgentWorkedRules.isPaid(place: s.placeID, start: s.start, by: c, among: facts.contracts, calendar: calendar) { continue }
            job.sessions.append(PaySessionInput(id: s.id, start: s.start, end: s.end, chosenStart: s.chosenStart,
                                                chosenEnd: s.chosenEnd, isConfirmed: s.isConfirmed, unpaid: s.unpaid))
        }
        guard let c = job.contract else { return job }
        job.history = JobHistory.own(c, in: facts.contracts)
        job.employerKey = c.employerID?.uuidString ?? "none"
        job.employerName = c.employerName ?? ""
        job.rates = JobHistory.rates(of: c, in: facts.contracts, rates: facts.rates, calendar: calendar)
        job.leaves = facts.leaves.filter { $0.employerID == nil || $0.employerID == c.employerID }
        job.paidLeave = ArgentWorkedRules.paidLeave(shifts: facts.shifts, leaves: job.leaves, employerID: c.employerID, history: job.history, sessions: job.sessions,
                                                    now: now, calendar: calendar)
        let away: [LeaveFact] = ArgentJob.withoutPay(job.leaves)
        let paid: [LeaveFact] = job.leaves.filter { $0.isPaid }
        for s in facts.shifts where s.activity == .work && (s.employerID == nil || s.employerID == c.employerID) {
            if PlanningWeekRules.isOnLeave(s, leaves: paid, calendar: calendar) { job.absences.insert(s.id) }
            if PlanningWeekRules.isOnLeave(s, leaves: away, calendar: calendar) { job.unpaidLeave.append(s) } else { job.shifts.append(s) }
        }
        return job
    }

    /// Un par employeur en cours. Un seul job : le même que `from`.
    /// `during` : ceux qui ont fini dans cette période comptent aussi, leur dernière paie est de ce mois-là.
    static func every(facts: AppFacts, during: DateInterval? = nil, now: Date, calendar: Calendar) -> [ArgentJob] {
        let live: [ContractFact] = facts.jobs(during: during, now: now, calendar: calendar)
        if live.count < 2 { return [from(facts: facts, now: now, calendar: calendar)] }
        return live.map { from(facts: facts.own($0, calendar: calendar), now: now, calendar: calendar, followed: $0) }
    }

    /// Le job d'une session : celui de son lieu quand t'en as plusieurs.
    static func at(_ place: UUID?, on day: Date, facts: AppFacts, now: Date, calendar: Calendar) -> ArgentJob {
        guard facts.liveJobs(on: day, calendar: calendar).count > 1, let own = facts.contract(on: day, placeID: place, calendar: calendar) else {
            return from(facts: facts, now: now, calendar: calendar)
        }
        return from(facts: facts.only(own, on: day, calendar: calendar), now: now, calendar: calendar)
    }

    /// Congés qui retirent un créneau de la paie prévue. Un congé payé garde sa paie : ses créneaux restent comptés.
    static func withoutPay(_ leaves: [LeaveFact]) -> [LeaveFact] {
        return leaves.filter { !$0.isPaid }
    }

    /// Ce qui reste à faire après `now`, vu comme des sessions (jamais enregistrées). La fin du créneau en cours compte.
    func plannedSessions(after now: Date) -> [PaySessionInput] {
        // Un congé payé d'aujourd'hui est déjà compté en entier.
        let counted: Set<UUID> = Set(paidLeave.map { $0.id })
        return shifts.filter { $0.end > now && $0.end > $0.start && !counted.contains($0.id) }.map { (s: ShiftFact) -> PaySessionInput in
            // Créneau entamé : l'instant présent n'est pas une heure d'arrivée, il ne s'arrondit pas.
            return PaySessionInput(id: s.id, start: max(s.start, now), end: s.end, chosenStart: s.start < now ? now : nil, isAbsence: absences.contains(s.id))
        }
    }

    /// Le même contrat avec les créneaux encore à faire.
    func adding(_ planned: [PaySessionInput]) -> ArgentJob {
        var job: ArgentJob = self
        job.sessions += planned
        return job
    }

    /// Taux brut du jour, sinon le premier connu (pour les conversions "en heures de taf").
    func rate(on day: Date, calendar: Calendar) -> Decimal? {
        return PayCalculator.rate(on: day, rates: rates, calendar: calendar)
            ?? rates.min(by: { (a: PayRateEntry, b: PayRateEntry) -> Bool in a.effectiveDate < b.effectiveDate })?.hourlyGross
    }
}

/// Règles de convention (surcharges comprises), primes et ratio net : les mêmes que l'écran Paie.
struct ArgentConfig: Equatable {
    var rules: ConventionRules = ConventionRules()
    var premiums: [PayPremium] = []
    var netRatio: Decimal = PayMath.decimal(PayPreferences.defaultNetRatio)
    var packName: String = ""
    /// Le même salaire chaque mois, d'après ton choix ou tes fiches.
    var isMonthly: Bool = false

    static func load(facts: AppFacts, job: ArgentJob, defaults: UserDefaults = UserDefaults.standard) -> ArgentConfig {
        let pack: ConventionPack = ArgentConfig.pack(facts: facts, contract: job.contract)
        var config: ArgentConfig = ArgentConfig()
        config.rules = rules(facts: facts, contract: job.contract, history: job.history, calendar: Calendar.current, defaults: defaults)
        config.premiums = PremiumStore.premiums(for: job.employerKey, in: PremiumStore.load(defaults: defaults).premiums)
        config.netRatio = PayMath.decimal(PayPreferences.netRatio(defaults: defaults))
        config.packName = pack.name
        config.isMonthly = ArgentPayBasisData.load().isMonthly(employerKey: job.employerKey, weeklyHours: job.contract?.weeklyHours ?? 0,
                                                               slips: ArgentPayslipData.load())
        return config
    }

    static func pack(facts: AppFacts, contract: ContractFact?) -> ConventionPack {
        let conventionID: String? = facts.employers.first(where: { $0.id == contract?.employerID })?.conventionID
        return ConventionCatalog.pack(for: conventionID, in: ConventionCatalog.bundled.packs)
    }

    /// Les règles d'un contrat : tes valeurs, puis sa convention.
    static func rules(facts: AppFacts, contract: ContractFact?, history: [ContractFact], calendar: Calendar, defaults: UserDefaults = UserDefaults.standard) -> ConventionRules {
        let pack: ConventionPack = ArgentConfig.pack(facts: facts, contract: contract)
        let overrides: ConventionRules = ConventionOverrides.load(packID: pack.id, defaults: defaults)
        return ConventionOverrides.effectiveRules(pack: pack, overrides: overrides, contract: contract, history: history, calendar: calendar)
    }

    func net(_ grossCents: Int) -> Int {
        return PayMath.roundedCents(Decimal(grossCents) * netRatio / 100)
    }
}

struct ArgentEstimate: Equatable {
    var seconds: Int = 0
    var unratedSeconds: Int = 0
    var baseGrossCents: Int = 0
    var majorationCents: Int = 0
    var premiumGrossCents: Int = 0
    var premiumNetCents: Int = 0
    var grossCents: Int = 0
    var netCents: Int = 0

    static func + (a: ArgentEstimate, b: ArgentEstimate) -> ArgentEstimate {
        return ArgentEstimate(seconds: a.seconds + b.seconds, unratedSeconds: a.unratedSeconds + b.unratedSeconds,
                              baseGrossCents: a.baseGrossCents + b.baseGrossCents,
                              majorationCents: a.majorationCents + b.majorationCents,
                              premiumGrossCents: a.premiumGrossCents + b.premiumGrossCents,
                              premiumNetCents: a.premiumNetCents + b.premiumNetCents,
                              grossCents: a.grossCents + b.grossCents, netCents: a.netCents + b.netCents)
    }

    /// Estimation sur [start, end) (bornes à minuit). Une session à cheval sur la clôture est coupée à minuit.
    /// `periodicPremiums: false` pour une semaine : les primes mensuelles, annuelles et ponctuelles sont laissées de côté.
    static func compute(sessions: [PaySessionInput],
                        rates: [PayRateEntry],
                        config: ArgentConfig,
                        base: CalculationBase,
                        interval: DateInterval,
                        periodicPremiums: Bool = true,
                        now: Date,
                        calendar: Calendar) -> ArgentEstimate {
        let weekStart: Date = PayRules.weekStart(of: interval.start, calendar: calendar)
        let intervals: [PayInterval] = PayRules.retainedIntervals(sessions: sessions, base: base, now: now, calendar: calendar,
                                                                  window: (start: weekStart, end: interval.end))
        let result: PayRulesResult = PayRules.compute(
            intervals: intervals, periodStart: interval.start, periodEnd: interval.end, rules: config.rules,
            rateOnDay: { (day: Date) -> Decimal? in PayCalculator.rate(on: day, rates: rates, calendar: calendar) },
            calendar: calendar)
        var secondsByRate: [Decimal: Int] = [:]
        for piece in result.pieces {
            if let r = piece.hourlyGross { secondsByRate[r, default: 0] += piece.seconds }
        }
        var baseCents: Int = 0
        for (rate, secs) in secondsByRate {
            baseCents += PayMath.roundedCents(Decimal(secs) * rate / 3600)
        }
        let list: [PayPremium] = periodicPremiums ? config.premiums : config.premiums.filter { $0.frequency.supportsCondition }
        let premiums: PremiumsResult = PayRules.premiums(list, periodStart: interval.start, periodEnd: interval.end,
                                                         intervals: intervals, segments: result.segments,
                                                         grossBaseCents: baseCents + result.majorationCents, calendar: calendar)
        let gross: Int = baseCents + result.majorationCents + premiums.grossCents
        return ArgentEstimate(seconds: result.totalSeconds, unratedSeconds: result.unratedSeconds, baseGrossCents: baseCents,
                              majorationCents: result.majorationCents, premiumGrossCents: premiums.grossCents,
                              premiumNetCents: premiums.netCents, grossCents: gross,
                              netCents: config.net(gross) + premiums.netCents)
    }
}

/// Périodes de paie. `closingDay` : jour de clôture (1 à 31) ; 0 = dernier jour du mois (mois civil).
/// Avec 25 : la période de décembre va du 26 novembre au 25 décembre inclus.
enum ArgentPeriod {
    static func monthStart(_ date: Date, calendar: Calendar) -> Date {
        let c: DateComponents = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: c) ?? calendar.startOfDay(for: date)
    }

    static func addMonths(_ n: Int, to date: Date, calendar: Calendar) -> Date {
        return calendar.date(byAdding: .month, value: n, to: date) ?? date
    }

    static func addDays(_ n: Int, to date: Date, calendar: Calendar) -> Date {
        return calendar.date(byAdding: .day, value: n, to: date) ?? date
    }

    /// Le jour `day` du mois commençant à `monthStart`, ramené au dernier jour si le mois est plus court (0 = dernier).
    static func dayInMonth(_ day: Int, monthStart: Date, calendar: Calendar) -> Date {
        let count: Int = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 28
        let wanted: Int = day <= 0 ? count : min(day, count)
        return addDays(wanted - 1, to: monthStart, calendar: calendar)
    }

    /// Période qui contient `date`, décalée de `offset` périodes. Fin exclue (lendemain de la clôture à minuit).
    static func interval(containing date: Date, closingDay: Int, offset: Int = 0, calendar: Calendar) -> DateInterval {
        let day: Date = calendar.startOfDay(for: date)
        var anchor: Date = monthStart(day, calendar: calendar)
        if day > dayInMonth(closingDay, monthStart: anchor, calendar: calendar) {
            anchor = addMonths(1, to: anchor, calendar: calendar)
        }
        return interval(closingMonth: addMonths(offset, to: anchor, calendar: calendar), closingDay: closingDay, calendar: calendar)
    }

    /// Période qui se clôture dans le mois commençant à `closingMonth`.
    static func interval(closingMonth: Date, closingDay: Int, calendar: Calendar) -> DateInterval {
        let previous: Date = addMonths(-1, to: closingMonth, calendar: calendar)
        let start: Date = addDays(1, to: dayInMonth(closingDay, monthStart: previous, calendar: calendar), calendar: calendar)
        let end: Date = addDays(1, to: dayInMonth(closingDay, monthStart: closingMonth, calendar: calendar), calendar: calendar)
        return DateInterval(start: start, end: end)
    }

    /// Mois de clôture de la période (début du mois).
    static func closingMonth(of interval: DateInterval, calendar: Calendar) -> Date {
        return monthStart(addDays(-1, to: interval.end, calendar: calendar), calendar: calendar)
    }

    /// Clé stable "2026-12" du mois de clôture.
    static func key(_ month: Date, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.year, .month], from: month)
        let m: Int = c.month ?? 0
        return "\(c.year ?? 0)-" + (m < 10 ? "0\(m)" : "\(m)")
    }

    static func monthTitle(_ month: Date, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.year, .month], from: month)
        return HoursStatementBuilder.monthTitle(year: c.year ?? 0, month: c.month ?? 0)
    }

    static func dayText(_ date: Date, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.month, .day], from: date)
        let m: Int = c.month ?? 1
        let name: String = (m >= 1 && m <= 12) ? HoursStatementBuilder.monthNames[m - 1] : ""
        let d: Int = c.day ?? 1
        return (d == 1 ? "1er" : "\(d)") + " " + name
    }

    /// "du 26 novembre au 25 décembre" (dernier jour inclus), « novembre » pour un mois entier.
    static func rangeText(_ interval: DateInterval, calendar: Calendar) -> String {
        let last: Date = addDays(-1, to: interval.end, calendar: calendar)
        if let month = calendar.dateInterval(of: .month, for: interval.start), month == interval {
            let index: Int = calendar.component(.month, from: interval.start) - 1
            if HoursStatementBuilder.monthNames.indices.contains(index) { return HoursStatementBuilder.monthNames[index] }
        }
        return "du " + dayText(interval.start, calendar: calendar) + " au " + dayText(last, calendar: calendar)
    }

    /// Jours entre aujourd'hui et le jour de clôture (0 = clôture ce soir).
    static func daysBeforeClosing(_ interval: DateInterval, now: Date, calendar: Calendar) -> Int {
        let last: Date = addDays(-1, to: interval.end, calendar: calendar)
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: last).day ?? 0
    }
}

/// Saisies au clavier. Vide ou illisible : nil, jamais zéro inventé.
enum ArgentParse {
    /// Montant en euros vers centimes. Accepte "0".
    static func cents(_ text: String) -> Int? {
        let t: String = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t == "0" { return 0 }
        return PayRules.parseMoneyCents(t)
    }

    /// Heures décimales ("151,67") ou écrites (« 86 h 40 », « 7:30 ») vers minutes, de 0 à 744.
    static func minutes(_ text: String) -> Int? {
        let parts: [String] = text.lowercased().filter { !$0.isWhitespace }.replacingOccurrences(of: ":", with: "h").components(separatedBy: "h")
        if parts.count == 2, let hours = Int(parts[0]), hours >= 0, hours <= 744 {
            if parts[1].isEmpty { return hours * 60 }
            guard parts[1].count == 2, let rest = Int(parts[1]), rest >= 0, rest < 60 else { return nil }
            return hours * 60 + rest
        }
        let t: String = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let h = Double(t), h.isFinite, h >= 0, h <= 744 else { return nil }
        return Int((h * 60).rounded())
    }

    static func number(_ text: String, max limit: Double) -> Double? {
        let t: String = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let v = Double(t), v.isFinite, v >= 0, v <= limit else { return nil }
        return v
    }

    static func text(cents: Int?) -> String {
        guard let c = cents else { return "" }
        let r: Int = abs(c % 100)
        return "\(c / 100)," + (r < 10 ? "0\(r)" : "\(r)")
    }
}
