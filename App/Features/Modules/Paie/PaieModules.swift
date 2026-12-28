import SwiftUI

/// Argent : point d'entrée unique des modules de ce groupe.
enum PaieModules: ModuleGroup {
    static let ids: [String] = [
        "simulator",
        "month_forecast",
        "premium_planner",
        "live_earnings",
        "true_hourly_rate",
        "pay_date",
        "price_tag",
        "job_duel",
        "savings",
        "pay_period",
        "payslip_check",
        "pay_reconciliation",
        "expenses",
        "travel_cost",
        "tax_threshold",
        "tips",
        "debts",
        "subscriptions",
        "until_payday"
    ]

    /// Écran d'un module, nil pour un identifiant d'un autre groupe.
    @MainActor
    static func screen(for id: String) -> AnyView? {
        switch id {
        case "simulator": return AnyView(ArgentSimulatorView())
        case "month_forecast": return AnyView(ArgentForecastView())
        case "premium_planner": return AnyView(ArgentPremiumPlannerView())
        case "live_earnings": return AnyView(ArgentLiveView())
        case "true_hourly_rate": return AnyView(ArgentTrueRateView())
        case "pay_date": return AnyView(ArgentPayDateView())
        case "price_tag": return AnyView(ArgentPriceView())
        case "job_duel": return AnyView(JobDuelView())
        case "savings": return AnyView(ArgentSavingsView())
        case "pay_period": return AnyView(ArgentPayPeriodView())
        case "payslip_check": return AnyView(ArgentPayslipView())
        case "pay_reconciliation": return AnyView(ArgentReconciliationView())
        case "expenses": return AnyView(ArgentExpensesView())
        case "travel_cost": return AnyView(ArgentTravelView())
        case "tax_threshold": return AnyView(ArgentTaxView())
        case "tips": return AnyView(TipsView())
        case "debts": return AnyView(DebtsView())
        case "subscriptions": return AnyView(SubscriptionsView())
        case "until_payday": return AnyView(UntilPaydayView())
        default: return nil
        }
    }

    static func nudges(facts: AppFacts, active: Set<String>, now: Date, calendar: Calendar) -> [ModuleNudge] {
        var out: [ModuleNudge] = []
        let job: ArgentJob = ArgentJob.from(facts: facts, now: now, calendar: calendar)
        if active.contains("pay_period"), job.contract != nil,
           let n = ArgentNudges.closing(data: ArgentPeriodData.load(), employerKey: job.employerKey, now: now, calendar: calendar) {
            out.append(n)
        }
        if active.contains("pay_date"),
           let n = ArgentNudges.payDay(data: ArgentPayDateData.load(), employerKey: job.employerKey, now: now, calendar: calendar) {
            out.append(n)
        }
        if active.contains("savings") {
            let data: ArgentSavingsData = ArgentSavingsData.load()
            if let n = ArgentNudges.goal(data: data) { out.append(n) }
            if active.contains("pay_date"),
               let n = ArgentNudges.saveNow(data: data, pay: ArgentPayDateData.load(), employerKey: job.employerKey, now: now, calendar: calendar) {
                out.append(n)
            }
        }
        if active.contains("expenses"), let n = ArgentNudges.owed(data: ArgentExpensesData.load(), now: now, calendar: calendar) {
            out.append(n)
        }
        if active.contains("travel_cost"), let n = ArgentNudges.transit(data: ArgentTravelData.load(), weeklyHours: job.contract?.weeklyHours ?? 0) {
            out.append(n)
        }
        if active.contains("pay"), active.contains("work_messages"),
           let n = ArgentNudges.smic(SmicGap.of(job, base: facts.base, birth: CTPrefs.birthDate(),
                                                override: UserDefaults.standard.double(forKey: PayPreferences.Key.smicOverride), now: now, calendar: calendar)) {
            out.append(n)
        }
        if active.contains(UntilPayday.moduleID), let n = UntilPayday.nudge(NotedActions.untilPayday(facts: facts, now: now, calendar: calendar), now: now, calendar: calendar) { out.append(n) }
        if active.contains(Subscriptions.moduleID), let n = Subscriptions.nudge(SubscriptionsData.load(), now: now, calendar: calendar) { out.append(n) }
        if active.contains(Debts.moduleID), let n = Debts.nudge(DebtsData.load(), now: now, calendar: calendar) { out.append(n) }
        if active.contains("tips"), let n = Tips.nudge(TipsData.load(), facts: facts, now: now) { out.append(n) }
        if active.contains("tax_threshold"), job.hasRate, !AskSalaried.isPlain(facts, age: JobPerks.age(birth: CTPrefs.birthDate(), on: now, calendar: calendar), now: now, calendar: calendar) {
            let year: Int = calendar.component(.year, from: now)
            let data: ArgentTaxData = ArgentTaxData.load()
            let threshold: Int = data.thresholdCents[String(year)] ?? ArgentTaxThreshold.known(year: year)?.cents ?? 0
            let income: Int = ArgentTaxThreshold.everyJob(
                year: year, facts: facts, closings: PayMonth.closings(isActive: active.contains("pay_period")),
                payDates: active.contains("pay_date") ? ArgentPayDateData.load() : ArgentPayDateData(), now: now, calendar: calendar) {
                ArgentConfig.load(facts: facts, job: $0)
            }.netCents + (data.otherCents[String(year)] ?? 0)
            if let n = ArgentNudges.tax(year: year, incomeCents: income, thresholdCents: threshold) {
                out.append(n)
            }
        }
        return out
    }
}
