import SwiftUI

// Modules month_forecast, premium_planner et live_earnings.

struct ArgentForecastView: View {
    var body: some View {
        ArgentScreen(title: "Fin de mois") { (ctx: ArgentContext) in
            ArgentForecastBody(ctx: ctx)
        }
    }
}

private struct ArgentForecastBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    @AppStorage("plt.month_forecast.extraCents") private var extraCents: Int = 0
    let ctx: ArgentContext
    @State private var extraText: String = ""

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }

    private var interval: DateInterval {
        return ArgentPeriod.interval(containing: ctx.now, closingDay: ctx.closingDay(periodActive: modules.isActive("pay_period")),
                                     calendar: ctx.calendar)
    }

    private var expensesCents: Int {
        guard modules.isActive("expenses") else { return 0 }
        return ArgentExpenses.ownCents(ArgentExpensesData.load().expenses, in: interval)
    }

    private var savingsCents: Int {
        guard modules.isActive("savings") else { return 0 }
        return ArgentSavings.monthlyTotalCents(ArgentSavingsData.load().goals)
    }

    var body: some View {
        let period: DateInterval = interval
        let expenses: Int = expensesCents
        let savings: Int = savingsCents
        let forecast: ArgentForecast = ArgentForecast.compute(job: ctx.job, config: ctx.config, base: ctx.base, interval: period,
                                                              deductionsCents: expenses + savings + extraCents,
                                                              now: ctx.now, calendar: ctx.calendar)
        let low: String = money.text(forecast.lowCents)
        let high: String = money.text(forecast.highCents)
        ArgentHeadline(label: "Reste estimé, " + ArgentPeriod.rangeText(period, calendar: ctx.calendar),
                       value: money.about(forecast.likelyCents),
                       note: "Entre \(low) et \(high).")
        details(forecast, expenses: expenses, savings: savings)
        received(period)
        PLTCard {
            ArgentField(label: "Dépenses prévues ce mois-ci", text: $extraText)
            Button("Prendre en compte") {
                extraCents = ArgentParse.cents(extraText) ?? 0
            }
            .buttonStyle(.pltSecondary)
        }
        .onAppear { if extraCents > 0 { extraText = ArgentParse.text(cents: extraCents) } }
        ArgentNote(forecast.usesAverage
                   ? "Aucun créneau prévu : j'ai supposé que tu continues au rythme des 28 derniers jours. D'où la fourchette large."
                   : "Le reste du mois vient de ton planning. Estimation avant impôt, pas un conseil financier.")
    }

    private func details(_ f: ArgentForecast, expenses: Int, savings: Int) -> some View {
        PLTListGroup {
            PLTRow(title: "Déjà fait (net)", value: money.about(f.realisedNetCents))
            PLTRow(title: "Encore à faire (net)", subtitle: f.usesAverage ? "D'après ta moyenne récente" : "D'après ton planning",
                   value: money.about(f.toComeNetCents))
            PLTRow(title: "Frais notés", subtitle: modules.isActive("expenses") ? nil : "Module Suivi des frais éteint",
                   value: money.text(expenses))
            PLTRow(title: "Mis de côté", subtitle: modules.isActive("savings") ? nil : "Module Épargne éteint",
                   value: money.text(savings))
            PLTRow(title: "Dépenses prévues", value: money.text(extraCents), showsSeparator: false)
        }
    }

    /// Ce que tu touches ce mois-ci, si le virement suit la paie d'un mois.
    @ViewBuilder
    private func received(_ period: DateInterval) -> some View {
        if modules.isActive("pay_date"), ArgentPayDateData.load().rules[ctx.job.employerKey]?.monthOffset == 1 {
            let previous: DateInterval = ArgentPeriod.interval(
                containing: ctx.now, closingDay: ctx.closingDay(periodActive: modules.isActive("pay_period")),
                offset: -1, calendar: ctx.calendar)
            PLTListGroup {
                PLTRow(title: "Ce que tu touches ce mois-ci", subtitle: "La paie de la période d'avant",
                       value: money.about(ctx.estimate(previous).netCents), showsSeparator: false)
            }
        }
    }
}

struct ArgentPremiumPlannerView: View {
    var body: some View {
        ArgentScreen(title: "Primes à venir") { (ctx: ArgentContext) in
            ArgentPremiumBody(ctx: ctx)
        }
    }
}

private struct ArgentPremiumBody: View {
    @Environment(AppSettings.self) private var settings
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    @AppStorage("plt.premium_planner.startHour") private var startHour: Int = 9
    @AppStorage("plt.premium_planner.hours") private var hours: Int = 6
    let ctx: ArgentContext
    @State private var chosen: Set<Date> = []

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }

    var body: some View {
        let days: [ArgentSpecialDay] = ArgentPremiumPlanner.days(from: ctx.now, count: 60, startHour: startHour, hours: hours,
                                                                 job: ctx.job, config: ctx.config, calendar: ctx.calendar)
        let total: Int = days.filter { chosen.contains($0.day) }.reduce(0) { $0 + $1.extraGrossCents }
        ArgentHeadline(label: "Supplément des jours cochés", value: money.about(ctx.config.net(total)),
                       note: "Net, en plus de tes heures normales. Brut : " + money.text(total) + ".")
        PLTCard {
            Stepper("Créneau à partir de \(startHour) h", value: $startHour, in: 0...23)
                .frame(minHeight: 44)
            Stepper("Pendant \(hours) h", value: $hours, in: 1...12)
                .frame(minHeight: 44)
        }
        PLTListGroup {
            ForEach(days, id: \.day) { (d: ArgentSpecialDay) in
                row(d)
            }
        }
        ArgentNote("Dimanches et fériés des 60 prochains jours, hors Alsace-Moselle. Règles : " + ctx.config.packName
                   + ". Heures supplémentaires non comptées ici. Ta convention ou ton entreprise peut faire autrement.")
    }

    private func row(_ d: ArgentSpecialDay) -> some View {
        let on: Bool = chosen.contains(d.day)
        let kind: String = d.isHoliday ? "Férié" : "Dimanche"
        let extra: String = d.extraGrossCents > 0 ? "+" + money.text(d.extraGrossCents) + " brut" : "Aucune majoration dans tes règles"
        return PLTRow(symbol: on ? "checkmark.circle.fill" : "circle",
                      title: kind + " " + ArgentPeriod.dayText(d.day, calendar: ctx.calendar),
                      subtitle: extra,
                      action: {
                          toggle(d.day)
                      })
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func toggle(_ day: Date) {
        if chosen.contains(day) {
            chosen.remove(day)
        } else {
            chosen.insert(day)
        }
    }
}

struct ArgentLiveView: View {
    var body: some View {
        ArgentScreen(title: "Gains en direct") { (ctx: ArgentContext) in
            ArgentLiveBody(ctx: ctx)
        }
    }
}

private struct ArgentLiveBody: View {
    @Environment(AppSettings.self) private var settings
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    @AppStorage("plt.live_earnings.gross") private var showsGross: Bool = false
    let ctx: ArgentContext
    @State private var revealed: Bool = false

    private var running: PaySessionInput? {
        return ctx.job.sessions.last(where: { $0.end == nil && $0.isConfirmed })
    }

    var body: some View {
        if let session = running {
            TimelineView(.periodic(from: session.start, by: 1)) { timeline in
                counter(now: timeline.date, start: session.start)
            }
            Toggle("Afficher en brut", isOn: $showsGross)
                .frame(minHeight: 44)
            ArgentNote("Estimation avec les majorations de l'instant, avant impôt. Le compteur ne défile que quand cet écran est ouvert.")
        } else {
            PLTCard {
                PLTEmptyState(symbol: "timer", title: "Aucune session en cours",
                              message: "Démarre une session de taf depuis l'Accueil : le compteur s'affiche ici.")
            }
        }
    }

    private func counter(now: Date, start: Date) -> some View {
        let gain: ArgentEstimate? = ArgentLive.gain(job: ctx.job, config: ctx.config, base: ctx.base, now: now, calendar: ctx.calendar)
        let masked: Bool = hidden && !revealed
        let money: ArgentMoney = ArgentMoney(settings: settings, hidden: masked)
        let cents: Int = (showsGross ? gain?.grossCents : gain?.netCents) ?? 0
        return Button {
            revealed.toggle()
        } label: {
            ArgentHeadline(label: showsGross ? "Gagné depuis le début (brut)" : "Gagné depuis le début (net)",
                           value: money.about(cents),
                           note: "En cours depuis " + Formatting.timer(seconds: max(0, Int(now.timeIntervalSince(start))))
                               + (masked ? ". Touche pour voir." : "."))
        }
        .buttonStyle(.plain)
    }
}
