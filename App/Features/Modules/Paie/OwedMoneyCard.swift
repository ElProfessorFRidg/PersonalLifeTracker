import SwiftUI

/// « On te doit » : une ligne par somme, chacune ouvre la fonction qui la réclame. Rien à réclamer : rien à l'écran.
struct OwedMoneyCard: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
    @AppStorage("plt.age_rules.birth") private var birthStamp: Double = 0
    @AppStorage(PayPreferences.Key.smicOverride) private var smicOverride: Double = 0
    let isMasked: Bool

    var body: some View {
        FactsReader { (facts: AppFacts) in
            let lines: [OwedMoney.Line] = found(facts)
            if !lines.isEmpty { card(lines) }
        }
    }

    private func card(_ lines: [OwedMoney.Line]) -> some View {
        let money: ArgentMoney = ArgentMoney(settings: settings, hidden: isMasked)
        let total: Int = OwedMoney.totalCents(lines)
        return PLTCard {
            HStack(alignment: .firstTextBaseline) {
                Text("On te doit").font(.headline)
                Spacer(minLength: Theme.Spacing.s)
                Text(money.about(total))
                    .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                    .contentTransition(.numericText(value: Double(total)))
                    .pltAnimation(.snappy, value: total)
            }
            .foregroundStyle(palette.textPrimary)
            .accessibilityElement(children: .combine)
            VStack(spacing: 0) {
                ForEach(lines) { (line: OwedMoney.Line) in
                    NavigationLink {
                        PLTLazyScreen {
                            if line.moduleID == "work_messages" {
                                WorkMessageView(kind: .minimum)
                            } else {
                                ModuleScreens.screen(for: line.moduleID) ?? AnyView(EmptyView())
                            }
                        }
                    } label: {
                        PLTRow(symbol: line.symbol, tone: .neutral, title: line.title, subtitle: line.detail, value: money.text(line.cents),
                               showsChevron: true, showsSeparator: line.id != lines.last?.id)
                    }
                    .buttonStyle(.pltRow)
                }
            }
            .padding(.horizontal, -Theme.Spacing.m)
            CTNote(text: "Estimation. À vérifier")
        }
    }

    private func found(_ facts: AppFacts) -> [OwedMoney.Line] {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let job: ArgentJob = ArgentJob.from(facts: facts, now: now, calendar: calendar)
        let slips: ArgentPayslipData = ArgentPayslipData.load()
        var gap: Int = 0
        var netPerHour: Int = 0
        let extra: Int = modules.isActive("extra_time") ? OwedMoney.extraMinutes(CTExtraTimeView.store.load(defaultValue: []), slips: slips, calendar: calendar) : 0
        // Sans fiche saisie, rien à comparer : six mois de paie ne sont pas recalculés pour rien.
        let hasSlip: Bool = slips.slips.values.contains(where: { $0.paidMinutes != nil })
        if hasSlip || extra > 0, let rate = PayRateRules.current(job.rates, on: now, calendar: calendar) {
            let ctx: ArgentContext = ArgentContext(facts: facts, job: job, config: ArgentConfig.load(facts: facts, job: job), now: now, calendar: calendar)
            if hasSlip { gap = ArgentReconciliation.totalGapMinutes(ctx.reconciliation(slips: slips, closingDay: ctx.closingDay(periodActive: modules.isActive("pay_period")))) }
            netPerHour = PayMath.roundedCents(rate.hourlyGross * ctx.config.netRatio)
        }
        let birth: Date? = birthStamp == 0 ? nil : Date(timeIntervalSince1970: birthStamp)
        let short: SmicGap? = SmicGap.of(job, base: facts.base, birth: birth, override: smicOverride, now: now, calendar: calendar)
        let netShort: Int = short.map { ArgentConfig.load(facts: facts, job: job).net($0.grossCents) } ?? 0
        return OwedMoney.lines(gapMinutes: gap, netPerHour: netPerHour, expenses: modules.isActive("expenses") ? ArgentExpensesData.load().expenses : [],
                               travel: modules.isActive("travel_cost") ? ArgentTravelData.load() : ArgentTravelData(), weeklyHours: job.contract?.weeklyHours ?? 0,
                               smicCents: netShort, extraMinutes: extra)
    }
}
