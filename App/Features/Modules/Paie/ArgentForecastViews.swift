import SwiftUI

// Modules month_forecast (dans Paie), premium_planner et live_earnings.

/// Module month_forecast, dans Paie : ce qu'il te reste à la fin du mois, tous tes jobs réunis, moins ce qui part.
struct LeftToSpendSection: View {
    let facts: AppFacts

    var body: some View {
        let ctx: ArgentContext = ArgentContext.make(facts)
        if ctx.job.hasRate { LeftToSpendBody(ctx: ctx) }
    }
}

private struct LeftToSpendBody: View {
    @Environment(\.pltOpenedPart) private var openedPart
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    @AppStorage("plt.month_forecast.extraCents") private var savedExtraCents: Int = 0
    /// Période de ces dépenses : celles d'un mois passé ne comptent plus.
    @AppStorage("plt.month_forecast.extraPeriod") private var extraPeriod: String = ""
    let ctx: ArgentContext
    @State private var extraText: String = ""
    @State private var isOpen: Bool = false

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }

    private var interval: DateInterval {
        return ArgentPeriod.interval(containing: ctx.now, closingDay: ctx.closingDay(periodActive: modules.isActive("pay_period")),
                                     calendar: ctx.calendar)
    }

    private var periodKey: String { return ArgentPeriod.key(interval.start, calendar: ctx.calendar) }
    private var extraCents: Int { return extraPeriod == periodKey ? savedExtraCents : 0 }

    private var expensesCents: Int {
        guard modules.isActive("expenses") else { return 0 }
        return ArgentExpenses.ownCents(ArgentExpensesData.load().expenses, in: interval)
    }

    private var savingsCents: Int {
        guard modules.isActive("savings") else { return 0 }
        return ArgentSavings.monthlyTotalCents(ArgentSavingsData.load().goals)
    }

    private var subscriptionsCents: Int {
        guard modules.isActive(Subscriptions.moduleID) else { return 0 }
        return Subscriptions.charged(SubscriptionsData.load(), in: interval, calendar: ctx.calendar)
    }

    var body: some View {
        let period: DateInterval = interval
        let monthly: Int = subscriptionsCents
        let expenses: Int = expensesCents
        let savings: Int = savingsCents
        let own: ArgentForecast = ArgentForecast.compute(job: ctx.job, config: ctx.config, base: ctx.base, interval: period,
                                                         deductionsCents: expenses + savings + monthly + extraCents,
                                                         now: ctx.now, calendar: ctx.calendar)
        let others: [ArgentForecast] = otherJobs(period)
        let forecast: ArgentForecast = others.reduce(own) { $0 + $1 }
        let low: String = money.text(forecast.lowCents)
        let high: String = money.text(forecast.highCents)
        // Un seul job et rien de retiré : le montant est déjà en haut de la page.
        let isKnown: Bool = others.isEmpty && expenses + savings + monthly + extraCents == 0
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Ce qu'il te reste", actionTitle: isOpen ? "Masquer" : "Détail", action: { withAnimation(.snappy) { isOpen.toggle() } })
            PLTListGroup {
                PLTRow(symbol: "chart.line.uptrend.xyaxis", title: others.isEmpty ? "Fin du mois" : "Fin du mois, tous tes jobs",
                       subtitle: forecast.lowCents == forecast.highCents ? nil : "Entre \(low) et \(high)",
                       value: isKnown ? nil : money.about(forecast.likelyCents), showsSeparator: false)
            }
            if isOpen {
                details(forecast, expenses: expenses, savings: savings, monthly: monthly)
                received(period)
                extraCard
                ArgentNote("Estimation avant impôt.")
            }
        }
        .onAppear { if openedPart == "month_forecast" { isOpen = true } }
    }

    /// Ton autre job, ou celui que t'as quitté ce mois-ci : son argent compte aussi. Les dépenses ne se retirent qu'une fois.
    private func otherJobs(_ period: DateInterval) -> [ArgentForecast] {
        return ArgentJob.every(facts: ctx.facts, during: period, now: ctx.now, calendar: ctx.calendar)
            .filter { $0.employerKey != ctx.job.employerKey && $0.hasRate }
            .map { (job: ArgentJob) -> ArgentForecast in
                ArgentForecast.compute(job: job, config: ArgentConfig.load(facts: ctx.facts, job: job), base: ctx.base, interval: period, deductionsCents: 0,
                                       now: ctx.now, calendar: ctx.calendar)
            }
    }

    private var extraCard: some View {
        PLTCard {
            ArgentField(label: "Dépenses prévues ce mois-ci", text: $extraText)
            Button("Prendre en compte") {
                savedExtraCents = ArgentParse.cents(extraText) ?? 0
                extraPeriod = periodKey
            }
            .buttonStyle(.pltSecondary)
            .disabled((ArgentParse.cents(extraText) ?? 0) == extraCents)
        }
        .onAppear { if extraCents > 0 { extraText = ArgentParse.text(cents: extraCents) } }
    }

    private func details(_ f: ArgentForecast, expenses: Int, savings: Int, monthly: Int) -> some View {
        PLTTicket(resultLabel: "Reste estimé", result: money.about(f.likelyCents)) {
            PLTTicketLine(label: f.isMonthly ? "Salaire du mois (net)" : "Déjà fait (net)", value: money.about(f.realisedNetCents))
            if f.usualNetCents < f.toComeNetCents || (f.toComeNetCents == 0 && !f.isMonthly) {
                PLTTicketLine(label: f.isMonthly ? "Heures en plus prévues (net)" : "Prévu au planning (net)", value: money.about(f.toComeNetCents - f.usualNetCents))
            }
            if f.usualNetCents > 0 {
                PLTTicketLine(label: "À faire, d'après tes jours habituels (net)", value: money.about(f.usualNetCents))
            }
            if modules.isActive("expenses"), expenses != 0 {
                PLTTicketLine(label: "Frais notés", value: money.text(-expenses))
            }
            if monthly != 0 {
                PLTTicketLine(label: "Abonnements", value: money.text(-monthly))
            }
            if modules.isActive("savings"), savings != 0 {
                PLTTicketLine(label: "Mis de côté", value: money.text(-savings))
            }
            if extraCents != 0 {
                PLTTicketLine(label: "Dépenses prévues", value: money.text(-extraCents))
            }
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
                       value: money.about(ctx.pay(previous).netCents), showsSeparator: false)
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
    @AppStorage("plt.premium_planner.startHour") private var chosenStart: Int?
    @AppStorage("plt.premium_planner.hours") private var chosenHours: Int?
    let ctx: ArgentContext
    @State private var chosen: Set<Date> = []
    /// Relues après un choix fait ici.
    @State private var picked: ArgentConfig? = nil

    private var config: ArgentConfig { return picked ?? ctx.config }

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }

    var body: some View {
        // Tes réglages, sinon tes horaires d'habitude.
        let usual: (startHour: Int, hours: Int)? = ArgentPremiumPlanner.typical(job: ctx.job, now: ctx.now, calendar: ctx.calendar)
        let startHour: Int = chosenStart ?? usual?.startHour ?? 9
        let hours: Int = chosenHours ?? usual?.hours ?? 6
        let days: [ArgentSpecialDay] = ArgentPremiumPlanner.days(from: ctx.now, count: 60, startHour: startHour, hours: hours,
                                                                 job: ctx.job, config: config, calendar: ctx.calendar)
        let mine: [ArgentSpecialDay] = days.filter { !$0.planned.isEmpty }
        let others: [ArgentSpecialDay] = Array(days.filter { $0.planned.isEmpty && $0.extraGrossCents > 0 }.prefix(8))
        let isKnown: Bool = days.contains(where: { $0.extraGrossCents > 0 })
        let total: Int = (mine + others.filter { chosen.contains($0.day) }).reduce(0) { $0 + $1.extraGrossCents }
        let asked: [Date] = (mine.isEmpty ? days : mine).map { $0.day }
        let pack: ConventionPack = ArgentConfig.pack(facts: ctx.facts, contract: ctx.job.contract)
        let waiting: [PackChoice.Rule] = OpenRates.waiting(days: asked, rules: config.rules, pack: pack, calendar: ctx.calendar)
        FonctionPage(title: "Primes à venir", hero: {
            hero(mine, total: total, isKnown: isKnown, isOpen: !waiting.isEmpty)
        }, content: {
            PaieOpenRates(days: asked, pack: pack, rules: config.rules,
                          onChange: { picked = ArgentConfig.load(facts: ctx.facts, job: ctx.job) })
            if !mine.isEmpty { plannedList(mine, isKnown: isKnown) }
            if !others.isEmpty { dayList(others, title: mine.isEmpty ? "Tu travailles quels jours ?" : "Et si tu travaillais aussi ?") }
            if !isKnown && waiting.isEmpty { ArgentConventionLink(employerKey: ctx.job.employerKey) }
            ArgentNote("Estimation selon " + ConventionPackName.spoken(ctx.config.packName) + ", hors Alsace-Moselle. À vérifier.")
        }, settings: {
            PLTCard {
                PLTStepperRow("Début", valueText: "\(startHour) h", value: Binding(get: { startHour }, set: { chosenStart = $0 }), in: 0...23, isKnown: chosenStart == nil && usual != nil, wraps: true)
                PLTStepperRow("Durée", valueText: "\(hours) h", value: Binding(get: { hours }, set: { chosenHours = $0 }), in: 1...12, isKnown: chosenHours == nil && usual != nil)
            }
        })
    }

    @ViewBuilder
    private func hero(_ mine: [ArgentSpecialDay], total: Int, isKnown: Bool, isOpen: Bool) -> some View {
        if isKnown {
            ReponseHero(label: mine.isEmpty ? "En plus de tes heures normales" : "En plus, avec ton planning",
                        value: money.about(config.net(total)), note: "Net, brut " + money.text(total))
        } else if mine.isEmpty {
            ReponseHero(label: "En plus de tes heures normales", value: isOpen ? "Choisis ton taux" : "Aucune majoration connue", note: "Dimanches et jours fériés")
        } else {
            ReponseHero(label: "Dimanches et fériés à ton planning", value: mine.count == 1 ? "1 jour" : "\(mine.count) jours",
                        note: isOpen ? "Majoration à choisir" : "Majoration inconnue")
        }
    }

    /// Les jours où tu travailles vraiment, comptés d'office.
    private func plannedList(_ mine: [ArgentSpecialDay], isKnown: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "À ton planning")
            PLTListGroup {
                ForEach(mine, id: \.day) { (d: ArgentSpecialDay) in
                    PLTRow(title: name(d), subtitle: hoursText(d), value: d.extraGrossCents > 0 ? "+" + money.text(d.extraGrossCents) + " brut" : nil,
                           showsSeparator: d.day != mine.last?.day)
                }
            }
        }
    }

    private func hoursText(_ d: ArgentSpecialDay) -> String {
        return d.planned.map { (s: PaySessionInput) -> String in
            // Déjà commencé : seul le reste du créneau est à venir.
            if s.start <= ctx.now { return "Encore jusqu'à " + Formatting.clock(s.end ?? s.start, calendar: ctx.calendar) }
            return Formatting.clock(s.start, calendar: ctx.calendar) + " à " + Formatting.clock(s.end ?? s.start, calendar: ctx.calendar)
        }.joined(separator: ", ")
    }

    private func name(_ d: ArgentSpecialDay) -> String {
        return (d.isHoliday ? "Férié" : "Dimanche") + " " + ArgentPeriod.dayText(d.day, calendar: ctx.calendar)
    }

    private func dayList(_ useful: [ArgentSpecialDay], title: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: title)
            PLTListGroup {
                ForEach(useful, id: \.day) { (d: ArgentSpecialDay) in
                    row(d, isLast: d.day == useful.last?.day)
                }
            }
        }
    }

    private func row(_ d: ArgentSpecialDay, isLast: Bool) -> some View {
        let on: Bool = chosen.contains(d.day)
        let extra: String = "+" + money.text(d.extraGrossCents) + " brut"
        return PLTRow(symbol: on ? "checkmark.circle.fill" : "circle",
                      title: name(d),
                      value: extra,
                      showsSeparator: !isLast,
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
        return ctx.job.sessions.last(where: { $0.end == nil && $0.isConfirmed }) ?? planned
    }

    /// Pas pointé, mais le créneau tourne : le bocal se remplit d'après le planning.
    private var planned: PaySessionInput? {
        guard let shift = HoursWaiting.unclocked(facts: ctx.facts, now: ctx.now, calendar: ctx.calendar), shift.activity == .work,
              ctx.job.shifts.contains(where: { $0.id == shift.id }) else { return nil }
        return PaySessionInput(id: shift.id, start: shift.start, end: nil)
    }

    private var job: ArgentJob {
        guard let session = planned else { return ctx.job }
        var known: ArgentJob = ctx.job
        known.sessions.append(session)
        return known
    }

    var body: some View {
        if let session = running {
            FonctionPage(title: "Gains en direct", hero: {
                TimelineView(.periodic(from: session.start, by: 1)) { timeline in
                    counter(now: timeline.date, start: session.start)
                }
                Picker("Montant", selection: $showsGross) {
                    Text("Net").tag(false)
                    Text("Brut").tag(true)
                }
                .pickerStyle(.segmented)
            }, content: {
                TimelineView(.periodic(from: session.start, by: 5)) { timeline in
                    jar(now: timeline.date, start: session.start)
                }
                ArgentNote(planned == nil ? "Estimation avant impôt." : "Estimation d'après ton planning, avant impôt.")
            })
        } else if let next = ctx.facts.nextShift(after: ctx.now, activity: .work), worth(next) > 0 {
            // Rien en cours : ce que le prochain créneau va remplir.
            FonctionPage(title: "Gains en direct", hero: {
                tappable(nextHero(next))
            }, content: {
                PLTCoinJar(savedCents: 0, targetCents: worth(next), symbol: settings.currency.symbol)
                    .frame(width: 190)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Spacing.m)
                ArgentNote("Net estimé, \(ctx.facts.payNote).")
            })
        } else {
            PLTScreen(title: "Gains en direct") {
                CTEmpty(symbol: "timer", title: "Aucune session de taf en cours")
            }
        }
    }

    private func nextHero(_ next: ShiftFact) -> ReponseHero {
        return ReponseHero(label: "Ton prochain taf", value: ArgentMoney(settings: settings, hidden: hidden && !revealed).about(worth(next)),
                           note: "\(DonneesText.capitalized(DonneesText.nearDay(next.start, calendar: ctx.calendar))), \(Formatting.clock(next.start, calendar: ctx.calendar)) à \(Formatting.clock(next.end, calendar: ctx.calendar))")
    }

    /// Un créneau entier, ses majorations comprises.
    private func worth(_ shift: ShiftFact) -> Int {
        if let gross = ctx.facts.gross(of: [shift], now: ctx.now, calendar: ctx.calendar) { return ctx.config.net(PayMath.roundedCents(PayMath.decimal(gross))) }
        return shift.minutes * PriceInHours.netHourlyCents(job: ctx.job, config: ctx.config, now: ctx.now, calendar: ctx.calendar) / 60
    }

    /// Le bocal est plein à la fin du créneau prévu. Sans créneau : une pièce par euro.
    private func jar(now: Date, start: Date) -> some View {
        let end: Date? = ctx.job.shifts.first(where: { $0.activity == .work && $0.start < now && $0.end > now && $0.end > start })?.end
        let full: Int? = end.flatMap { cents(at: $0) }
        let earned: Int = cents(at: now) ?? 0
        return VStack(spacing: Theme.Spacing.m) {
            PLTCoinJar(savedCents: earned, targetCents: full ?? max(CoinJar.capacity * 100, earned + 100), symbol: settings.currency.symbol, isLive: true)
                .frame(width: 190)
            if let end = end, let full = full {
                Text("Plein à \(Formatting.clock(end, calendar: ctx.calendar)) : \(ArgentMoney(settings: settings, hidden: hidden && !revealed).about(full))")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Spacing.m)
    }

    private func cents(at date: Date) -> Int? {
        let gain: ArgentEstimate? = ArgentLive.gain(job: job, config: ctx.config, base: ctx.base, now: date, calendar: ctx.calendar)
        return showsGross ? gain?.grossCents : gain?.netCents
    }

    private func counter(now: Date, start: Date) -> some View {
        let gain: ArgentEstimate? = ArgentLive.gain(job: job, config: ctx.config, base: ctx.base, now: now, calendar: ctx.calendar)
        let masked: Bool = hidden && !revealed
        let money: ArgentMoney = ArgentMoney(settings: settings, hidden: masked)
        let cents: Int = (showsGross ? gain?.grossCents : gain?.netCents) ?? 0
        let since: String = "En cours depuis " + Formatting.timer(seconds: max(0, Int(now.timeIntervalSince(start))))
        let rate: Int = ctx.job.rate(on: now, calendar: ctx.calendar).map { PayMath.roundedCents($0) } ?? 0
        return tappable(ReponseHero(label: cents > 0 ? "Gagné depuis le début" : "Premiers centimes dans un instant",
                                    value: cents > 0 ? money.about(cents) : money.text(rate),
                                    note: cents > 0 ? since : "Brut par heure. " + since))
    }

    /// Un montant masqué se montre au toucher. Déjà visible, il n'y a rien à toucher.
    @ViewBuilder
    private func tappable(_ hero: ReponseHero) -> some View {
        if hidden {
            Button { revealed.toggle() } label: { hero }
                .buttonStyle(.pltTap)
                .accessibilityHint(revealed ? "" : "Afficher le montant")
        } else {
            hero
        }
    }
}
