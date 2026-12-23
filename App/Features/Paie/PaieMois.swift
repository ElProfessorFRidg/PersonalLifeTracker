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

    /// Net avec les créneaux encore prévus, nil sans planning.
    var projectedNetCents: Int? { return curve.projectedCents.last }

    /// Contrat suivi par défaut, le même que dans les fonctions Argent.
    static func defaultContract(_ contracts: [Contract], today: Date) -> Contract? {
        let spans: [ContractSpan] = contracts.map { (c: Contract) -> ContractSpan in ContractSpan(id: c.uid, start: c.startDate, end: c.endDate) }
        return ContractRules.followedIndex(in: spans, at: today, calendar: Calendar.current).map { contracts[$0] }
    }

    /// Deux calculs au plus : le mois réel, et le même avec le planning si le mois est en cours.
    static func compute(contract: Contract, sessions: [WorkSession], payRates: [PayRate], shifts: [PlannedShift],
                        monthStart: Date, base: CalculationBase, netRatio: Double, now: Date, calendar: Calendar) -> PaieMois {
        let comps: DateComponents = calendar.dateComponents([.year, .month], from: monthStart)
        let context: PaieRulesContext = PaieRulesContext.load(contract: contract)
        let worked: [PaySessionInput] = PaieData.inputs(sessions: sessions, contract: contract)
        let leaves: [LeaveFact] = PaieMois.leaves(contract)
        let paidLeave: [PaySessionInput] = PaieData.paidLeave(shifts: shifts.map { (s: PlannedShift) -> ShiftFact in
            ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, employerID: s.employerUID)
        }, leaves: leaves, sessions: worked, contract: contract, now: now)
        let inputs: [PaySessionInput] = worked + paidLeave
        let monthEnd: Date = calendar.date(byAdding: .month, value: 1, to: monthStart) ?? monthStart
        let leaveSeconds: Int = paidLeave.filter { $0.start >= monthStart && $0.start < monthEnd }
            .reduce(0) { $0 + Int(($1.end ?? $1.start).timeIntervalSince($1.start)) }
        let rates: [PayRateEntry] = PaieData.rateEntries(contract: contract, payRates: payRates)
        let ratio: Decimal = PayMath.decimal(PayPreferences.clampedRatio(netRatio))

        func detail(_ list: [PaySessionInput]) -> PayDetailResult {
            return PayCalculator.monthDetail(year: comps.year ?? 0, month: comps.month ?? 1, sessions: list, rates: rates,
                                             base: base, netRatio: ratio, rules: context.rules, premiums: context.premiums,
                                             now: now, calendar: calendar)
        }

        let real: PayDetailResult = detail(inputs)
        var projection: PayDetailResult? = nil
        if calendar.isDate(monthStart, equalTo: now, toGranularity: .month) {
            let coming: [PaySessionInput] = planned(shifts, contract: contract, leaves: leaves, now: now)
            if !coming.isEmpty { projection = detail(inputs + coming) }
        }
        let curve: PayCumulativeCurve = PayDailyCumulative.curve(detail: real, projection: projection, monthStart: monthStart,
                                                                 today: now, calendar: calendar)
        return PaieMois(contract: contract, context: context, detail: real, curve: curve, paidLeaveSeconds: leaveSeconds)
    }

    /// Congés de cet employeur, ou sans employeur précisé.
    private static func leaves(_ contract: Contract) -> [LeaveFact] {
        let entries: [LeaveEntry] = (try? contract.modelContext?.fetch(FetchDescriptor<LeaveEntry>())) ?? []
        return entries.filter { $0.employerUID == nil || $0.employerUID == contract.employer?.uid }.map { (l: LeaveEntry) -> LeaveFact in
            LeaveFact(id: l.uid, startDay: l.startDay, endDay: l.endDay, kind: l.kindRaw, employerID: l.employerUID)
        }
    }

    /// Créneaux de taf à venir de cet employeur, ou sans employeur précisé, hors jours sans paie (maladie, sans solde).
    private static func planned(_ shifts: [PlannedShift], contract: Contract, leaves: [LeaveFact], now: Date) -> [PaySessionInput] {
        let employerUID: UUID? = contract.employer?.uid
        let away: [LeaveFact] = ArgentJob.withoutPay(leaves)
        return shifts
            .filter { (s: PlannedShift) -> Bool in
                s.activity == .work && s.start > now && s.end > s.start && (s.employerUID == nil || s.employerUID == employerUID)
                    && !PlanningWeekRules.isOnLeave(ShiftFact(start: s.start, end: s.end, employerID: s.employerUID), leaves: away, calendar: Calendar.current)
            }
            .map { (s: PlannedShift) -> PaySessionInput in
                PaySessionInput(id: s.uid, start: s.start, end: s.end, isConfirmed: true)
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
        let net: Int = mois.detail.netCents
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: 0) {
                PLTHeroCaption("Net estimé")
                GrandChiffre(money.about(net), size: 72)
                if let end = mois.projectedNetCents {
                    PLTHeroCaption("Fin du mois \(money.about(end)) avec le planning")
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { if hideAmounts { revealed.toggle() } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Net estimé, \(monthTitle), " + money.spoken(net))
            .accessibilityAddTraits(hideAmounts ? .isButton : [])
            if !mois.curve.isEmpty && !money.isMasked {
                PLTAreaCurve(points: mois.curve.netCents.map { Double($0) }, projected: mois.curve.projectedCents.map { Double($0) },
                             summary: curveSummary(net))
            }
        }
    }

    private func curveSummary(_ net: Int) -> String {
        let base: String = "Net cumulé jour par jour, " + money.spoken(net)
        guard let end = mois.projectedNetCents else { return base }
        return base + ", " + money.spoken(end) + " en fin de mois avec le planning"
    }
}
