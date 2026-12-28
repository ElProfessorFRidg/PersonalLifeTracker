import SwiftUI
import SwiftData

/// Le mois de paie d'un contrat, calculé une fois et partagé par Stats et Paie.
struct PaieMois {
    let contract: Contract
    let context: PaieRulesContext
    let detail: PayDetailResult
    let curve: PayCumulativeCurve
    /// Heures de congé payé comprises dans le mois.
    let paidLeaveSeconds: Int
    /// Le salaire du mois quand c'est le même chaque mois, nil à l'heure.
    let monthly: ArgentMonthlyStatement?
    private let monthlyEndCents: Int?
    /// Le net vraiment reçu, une fois le mois payé et le montant noté.
    var receivedCents: Int? = nil

    var netCents: Int { return monthly?.estimate.netCents ?? detail.netCents }
    var grossCents: Int { return monthly?.estimate.grossCents ?? detail.grossCents }
    /// Quelque chose à montrer : une session, ou un salaire qui n'en a pas besoin.
    var hasPay: Bool { return monthly != nil || detail.month.hasAnySession }

    /// Net avec les créneaux encore prévus, nil sans planning. Au mois, seulement si des heures en plus le font bouger.
    var projectedNetCents: Int? {
        guard monthly != nil else { return curve.projectedCents.last }
        return monthlyEndCents == netCents ? nil : monthlyEndCents
    }

    /// Les heures payées, ligne par ligne, quand le salaire est mensuel.
    var monthlyLines: [(label: String, value: String)] {
        guard let m = monthly else { return [] }
        var lines: [(label: String, value: String)] = [("Base du mois", Formatting.duration(minutes: m.baseMinutes))]
        if m.extraMinutes > 0 { lines.append(("Heures en plus", "+ " + Formatting.duration(minutes: m.extraMinutes))) }
        if m.absentMinutes > 0 { lines.append(("Absences non payées", "- " + Formatting.duration(minutes: m.absentMinutes))) }
        return lines
    }

    /// Contrat suivi par défaut, le même que dans les fonctions Argent.
    static func defaultContract(_ contracts: [Contract], today: Date) -> Contract? {
        let spans: [ContractSpan] = contracts.map { (c: Contract) -> ContractSpan in ContractSpan(id: c.uid, start: c.startDate, end: c.endDate) }
        return ContractRules.followedIndex(in: spans, at: today, calendar: Calendar.current).map { contracts[$0] }
    }

    /// Deux calculs au plus : le mois réel, et le même avec le planning si le mois est en cours.
    /// `period` : les dates de la paie quand elle ne va pas du 1er au dernier jour.
    static func compute(contract: Contract, sessions: [WorkSession], payRates: [PayRate], shifts: [PlannedShift],
                        monthStart: Date, period: DateInterval? = nil, base: CalculationBase, netRatio: Double, basis: ArgentPayBasisData = ArgentPayBasisData.load(),
                        received: [String: Int] = ArgentPayDateData.load().received,
                        now: Date, calendar: Calendar) -> PaieMois {
        let comps: DateComponents = calendar.dateComponents([.year, .month], from: monthStart)
        // Le mois et ses semaines entamées suffisent : deux ans d'heures ne se relisent pas à chaque ouverture.
        let monthEnd: Date = calendar.date(byAdding: .month, value: 1, to: monthStart) ?? monthStart
        let paid: DateInterval = period ?? DateInterval(start: monthStart, end: monthEnd)
        let near: DateInterval = PaieMois.window(paid, calendar: calendar)
        let sessions: [WorkSession] = sessions.filter { $0.startDate < near.end && ($0.endDate ?? now) > near.start }
        let shifts: [PlannedShift] = shifts.filter { $0.start < near.end && $0.end > near.start }
        let context: PaieRulesContext = PaieRulesContext.load(contract: contract)
        let worked: [PaySessionInput] = PaieData.inputs(sessions: sessions, contract: contract)
        let leaves: [LeaveFact] = PaieMois.leaves(contract)
        let paidLeave: [PaySessionInput] = PaieData.paidLeave(shifts: shifts.map { (s: PlannedShift) -> ShiftFact in
            ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, employerID: s.employerUID)
        }, leaves: leaves, sessions: worked, contract: contract, now: now)
        let inputs: [PaySessionInput] = worked + paidLeave
        let leaveSeconds: Int = paidLeave.filter { $0.start >= paid.start && $0.start < paid.end }
            .reduce(0) { $0 + Int(($1.end ?? $1.start).timeIntervalSince($1.start)) }
        let rates: [PayRateEntry] = PaieData.rateEntries(contract: contract, payRates: payRates)
        let ratio: Decimal = PayMath.decimal(PayPreferences.clampedRatio(netRatio))

        func detail(_ list: [PaySessionInput]) -> PayDetailResult {
            return PayCalculator.monthDetail(year: comps.year ?? 0, month: comps.month ?? 1, sessions: list, rates: rates,
                                             base: base, netRatio: ratio, rules: context.rules, premiums: context.premiums, period: period,
                                             now: now, calendar: calendar)
        }

        let real: PayDetailResult = detail(inputs)
        var projection: PayDetailResult? = nil
        var coming: [PaySessionInput] = []
        if paid.start <= now, now < paid.end {
            coming = planned(shifts, contract: contract, leaves: leaves, counted: Set(paidLeave.map { $0.id }), now: now)
            if !coming.isEmpty { projection = detail(inputs + coming) }
        }

        var job: ArgentJob = ArgentJob()
        job.contract = PaieData.fact(contract)
        job.history = PaieData.history(contract)
        job.employerKey = context.employerKey
        job.rates = rates
        job.sessions = worked
        job.paidLeave = paidLeave
        job.unpaidLeave = missed(shifts, contract: contract, leaves: leaves)
        var config: ArgentConfig = ArgentConfig()
        config.rules = context.rules
        config.premiums = context.premiums
        config.netRatio = ratio
        config.isMonthly = isMonthly(contract, basis: basis)
        func monthly(_ job: ArgentJob) -> ArgentMonthlyStatement? {
            return ArgentMonthlyPay.statement(job: job, config: config, base: base, interval: paid,
                                              now: now, calendar: calendar)
        }
        let curve: PayCumulativeCurve = PayDailyCumulative.curve(detail: real, projection: projection, monthStart: paid.start, periodEnd: paid.end,
                                                                 today: now, calendar: calendar)
        let got: Int? = paid.end <= now ? received[context.employerKey + "|" + ArgentPeriod.key(monthStart, calendar: calendar)] : nil
        return PaieMois(contract: contract, context: context, detail: real, curve: curve, paidLeaveSeconds: leaveSeconds, monthly: monthly(job),
                        monthlyEndCents: coming.isEmpty ? nil : monthly(job.adding(coming))?.estimate.netCents, receivedCents: got)
    }

    /// Les sessions et créneaux utiles au mois, lus seuls : le reste de l'historique ne passe pas en mémoire.
    static func near(_ monthStart: Date, period: DateInterval? = nil, context: ModelContext, calendar: Calendar) -> (sessions: [WorkSession], shifts: [PlannedShift]) {
        let span: DateInterval = window(period ?? FactPeriods.month(monthStart, calendar: calendar), calendar: calendar)
        let to: Date = span.end
        let from: Date = span.start.addingTimeInterval(-7 * 86_400)
        let shifts: FetchDescriptor<PlannedShift> = FetchDescriptor<PlannedShift>(
            predicate: #Predicate<PlannedShift> { $0.start < to && $0.start > from }, sortBy: [SortDescriptor(\.start)])
        return ((try? context.fetch(FetchDescriptor<WorkSession>.near(span))) ?? [], (try? context.fetch(shifts)) ?? [])
    }

    /// Le mois à ouvrir : celui qui vient de finir tant que le nouveau n'a pas de taf.
    static func opening(closingDay: Int = 0, context: ModelContext, now: Date = Date(), calendar: Calendar) -> Date {
        let span: DateInterval = DateInterval(start: ArgentPeriod.interval(containing: now, closingDay: closingDay, offset: -1, calendar: calendar).start,
                                              end: ArgentPeriod.interval(containing: now, closingDay: closingDay, calendar: calendar).end)
        let found: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>.near(span))) ?? []
        return OpeningMonth.start(workStarts: found.filter { $0.activity == .work }.map { $0.startDate }, closingDay: closingDay, now: now, calendar: calendar)
    }

    /// Deux semaines de chaque côté du mois : la semaine des heures en plus, et un arrondi qui déborde.
    static func window(_ period: DateInterval, calendar: Calendar) -> DateInterval {
        return DateInterval(start: calendar.date(byAdding: .day, value: -14, to: period.start) ?? period.start,
                            end: calendar.date(byAdding: .day, value: 14, to: period.end) ?? period.end)
    }

    /// Le même salaire chaque mois, d'après ton choix ou tes fiches de paie.
    static func isMonthly(_ contract: Contract, basis: ArgentPayBasisData) -> Bool {
        return basis.isMonthly(employerKey: contract.employer?.uid.uuidString ?? "none", weeklyHours: contract.weeklyHours,
                               slips: ArgentPayslipData.load())
    }

    /// Créneaux de cet employeur tombés sur une maladie ou un congé sans solde.
    private static func missed(_ shifts: [PlannedShift], contract: Contract, leaves: [LeaveFact]) -> [ShiftFact] {
        let away: [LeaveFact] = ArgentJob.withoutPay(leaves)
        if away.isEmpty { return [] }
        return shifts.filter { $0.activity == .work && ($0.employerUID == nil || $0.employerUID == contract.employer?.uid) }
            .map { (s: PlannedShift) -> ShiftFact in ShiftFact(id: s.uid, start: s.start, end: s.end, employerID: s.employerUID) }
            .filter { PlanningWeekRules.isOnLeave($0, leaves: away, calendar: Calendar.current) }
    }

    /// Congés de cet employeur, ou sans employeur précisé.
    private static func leaves(_ contract: Contract) -> [LeaveFact] {
        let entries: [LeaveEntry] = (try? contract.modelContext?.fetch(FetchDescriptor<LeaveEntry>())) ?? []
        return entries.filter { $0.employerUID == nil || $0.employerUID == contract.employer?.uid }.map { (l: LeaveEntry) -> LeaveFact in
            LeaveFact(id: l.uid, startDay: l.startDay, endDay: l.endDay, kind: l.kindRaw, employerID: l.employerUID)
        }
    }

    /// Ce qui reste à faire, fin du créneau en cours comprise, sauf un congé payé déjà compté : créneaux de taf de cet employeur, ou sans employeur précisé, hors jours sans paie (maladie, sans solde).
    private static func planned(_ shifts: [PlannedShift], contract: Contract, leaves: [LeaveFact], counted: Set<UUID>, now: Date) -> [PaySessionInput] {
        let employerUID: UUID? = contract.employer?.uid
        let away: [LeaveFact] = ArgentJob.withoutPay(leaves)
        let paid: [LeaveFact] = leaves.filter { $0.isPaid }
        return shifts
            .filter { (s: PlannedShift) -> Bool in
                s.activity == .work && s.end > now && s.end > s.start && !counted.contains(s.uid) && (s.employerUID == nil || s.employerUID == employerUID)
                    && !PlanningWeekRules.isOnLeave(ShiftFact(start: s.start, end: s.end, employerID: s.employerUID), leaves: away, calendar: Calendar.current)
            }
            .map { (s: PlannedShift) -> PaySessionInput in
                PaySessionInput(id: s.uid, start: max(s.start, now), end: s.end, chosenStart: s.start < now ? now : nil, isConfirmed: true,
                                isAbsence: PlanningWeekRules.isOnLeave(ShiftFact(start: s.start, end: s.end, employerID: s.employerUID), leaves: paid, calendar: Calendar.current))
            }
    }
}

/// Base du mois, heures en plus et absences d'un salaire mensuel, dans un ticket.
struct PaieMoisLignes: View {
    let mois: PaieMois

    var body: some View {
        let lines: [(label: String, value: String)] = mois.monthlyLines
        ForEach(0..<lines.count, id: \.self) { (i: Int) in
            PLTTicketLine(label: lines[i].label, value: lines[i].value)
        }
    }
}

/// Montants de la paie avec le mode discret.
struct PaieMontants {
    let settings: AppSettings
    let isMasked: Bool

    func about(_ cents: Int) -> String {
        if isMasked { return "••••" }
        return "≈\u{00A0}" + settings.formatMoney(PayMath.units(fromCents: cents))
    }

    func exact(_ cents: Int) -> String {
        return isMasked ? "••••" : settings.formatMoney(PayMath.units(fromCents: cents))
    }

    func spoken(_ cents: Int) -> String {
        if isMasked { return "Montant masqué. Touche deux fois pour l'afficher." }
        return "environ " + settings.formatMoney(PayMath.units(fromCents: cents))
    }
}

/// Le net du mois en très grand, puis sa courbe jour par jour. Toucher le montant l'affiche en mode discret.
struct PaieNetHero: View {
    @AppStorage(PayPreferences.Key.hideAmounts) private var hideAmounts: Bool = false
    @Binding var revealed: Bool
    let mois: PaieMois
    let settings: AppSettings
    let monthTitle: String

    private var money: PaieMontants { return PaieMontants(settings: settings, isMasked: hideAmounts && !revealed) }

    var body: some View {
        let net: Int = mois.netCents
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: 0) {
                PLTHeroCaption(mois.receivedCents == nil ? "Net estimé" : "Net reçu")
                GrandChiffre(mois.receivedCents.map { money.exact($0) } ?? money.about(net), size: 72)
                if mois.receivedCents != nil { PLTHeroCaption("Estimé \(money.about(net))") }
                if let end = mois.projectedNetCents {
                    PLTHeroCaption("Fin du mois \(money.about(end)) avec le planning")
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { if hideAmounts { revealed.toggle() } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenLabel(net))
            .accessibilityAddTraits(hideAmounts ? .isButton : [])
            // Un salaire fixe ne monte pas jour après jour.
            if mois.monthly == nil && !mois.curve.isEmpty && !money.isMasked {
                PLTAreaCurve(points: mois.curve.netCents.map { Double($0) }, projected: mois.curve.projectedCents.map { Double($0) },
                             summary: curveSummary(net))
            }
        }
    }

    private func spokenLabel(_ net: Int) -> String {
        let estimate: String = money.spoken(net)
        guard let got = mois.receivedCents, !money.isMasked else { return "Net estimé, \(monthTitle), \(estimate)" }
        return "Net reçu, \(monthTitle), \(money.exact(got)). Estimé, \(estimate)"
    }

    private func curveSummary(_ net: Int) -> String {
        let base: String = "Net cumulé jour par jour, " + money.spoken(net)
        guard let end = mois.projectedNetCents else { return base }
        return base + ", " + money.spoken(end) + " en fin de mois avec le planning"
    }
}
