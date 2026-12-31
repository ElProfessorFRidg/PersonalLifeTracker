import SwiftUI

/// Module leaving_job : ce qu'on te doit à la fin, le préavis, le message et les papiers.
struct LeavingJobView: View {
    var body: some View {
        ArgentScreen(title: "Je pars") { (ctx: ArgentContext) in
            if let contract = ctx.job.contract {
                LeavingBody(ctx: ctx, contract: JobHistory.whole(contract, in: ctx.facts.contracts, sameKind: true, calendar: ctx.calendar))
            }
        }
    }
}

private struct LeavingBody: View {
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    @AppStorage(FirstName.key) private var firstName: String = ""
    let ctx: ArgentContext
    let contract: ContractFact

    @State private var choice: LeavingChoice
    @State private var checked: [String]
    @State private var grossText: String
    @State private var daysText: String
    /// Tout le contrat recompté : gardé tant que tu ne changes que des cases ou du texte.
    @State private var keptGross: Memo<GrossKey, (contract: Int, month: Int)> = Memo()

    init(ctx: ArgentContext, contract: ContractFact) {
        self.ctx = ctx
        self.contract = contract
        let saved: LeavingChoice = LeavingData.load().choices[contract.id.uuidString] ?? LeavingChoice()
        _choice = State(initialValue: saved)
        _checked = State(initialValue: EndChecklistStore.checked(for: contract.id))
        _grossText = State(initialValue: saved.grossCents.map { ArgentParse.text(cents: $0) } ?? "")
        _daysText = State(initialValue: saved.daysLeft.map { CongesFormat.number($0) } ?? "")
    }

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }
    private var today: Date { return ctx.calendar.startOfDay(for: ctx.now) }

    /// Le terme du contrat, sauf si tu pars avant. Sans terme : la fin du mois.
    private var lastDay: Date {
        if let end = contract.end, !choice.leavesEarly { return ctx.calendar.startOfDay(for: end) }
        if let chosen = choice.lastDay { return chosen }
        return ArgentPeriod.addDays(-1, to: FactPeriods.month(ctx.now, calendar: ctx.calendar).end, calendar: ctx.calendar)
    }

    private var isHolidayJob: Bool {
        return choice.isHolidayJob ?? LeavingJob.looksLikeHolidayJob(start: contract.start, end: contract.end ?? lastDay, calendar: ctx.calendar)
    }

    private var bonusPercent: Int { return LeavingJob.bonusPercent(kind: contract.kind, choice: choice, isHolidayJob: isHolidayJob) }

    // MARK: Les montants

    private func gross(from start: Date, to end: Date) -> Int {
        if end <= start { return 0 }
        let known: Int = ctx.estimate(DateInterval(start: start, end: end)).grossCents
        let first: Date? = ctx.job.sessions.map { $0.start }.filter { $0 >= contract.start }.min()
        let missing: Int = LeavingJob.unknownDays(from: start, to: end, firstKnown: first, now: ctx.now, calendar: ctx.calendar)
        let rate: Double = PayCalculator.rate(on: min(end, ctx.now), rates: ctx.job.rates, calendar: ctx.calendar).map { PayMath.double($0) } ?? contract.hourlyGross ?? 0
        return LeavingJob.grossCents(known: known, unknownDays: missing, weeklyHours: contract.weeklyHours, hourlyGross: rate)
    }

    private struct GrossKey: Equatable {
        let facts: SlowKey
        let config: ArgentConfig
        let contract: ContractFact
        let after: Date
    }

    private struct Sums {
        let gross: Int
        let days: (acquired: Double, left: Double)
        let pay: LeavingPay
    }

    private var sums: Sums {
        let after: Date = ArgentPeriod.addDays(1, to: lastDay, calendar: ctx.calendar)
        let start: Date = ctx.calendar.startOfDay(for: contract.start)
        let month: Date = max(start, ArgentPeriod.monthStart(lastDay, calendar: ctx.calendar))
        let key: GrossKey = GrossKey(facts: SlowKey(ctx.facts, now: ctx.now, every: 300, calendar: ctx.calendar), config: ctx.config, contract: contract, after: after)
        let grosses: (contract: Int, month: Int) = keptGross(key) { (gross(from: start, to: after), gross(from: month, to: after)) }
        let days: (acquired: Double, left: Double) = contract.kind == .stage ? (0, 0)
            : LeavingJob.leaveDays(contract: contract, lastDay: lastDay, leaves: ctx.job.leaves, params: LeaveParameters.load(from: UserDefaults.standard).following(ctx.facts, now: ctx.now, calendar: ctx.calendar), calendar: ctx.calendar)
        let pay: LeavingPay = LeavingJob.pay(wageCents: grosses.month, grossCents: choice.grossCents ?? grosses.contract, bonusPercent: bonusPercent,
                                             acquired: days.acquired, left: choice.daysLeft ?? days.left)
        return Sums(gross: grosses.contract, days: days, pay: pay)
    }

    private func net(_ cents: Int) -> String { return money.about(ctx.config.net(cents)) }

    var body: some View {
        let known: Sums = sums
        FonctionPage(title: "Je pars", hero: {
            ReponseHero(label: "Dernière paie, tout compris", value: net(known.pay.totalCents),
                        note: DonneesText.capitalized(DonneesText.day(lastDay, calendar: ctx.calendar)))
        }, content: {
            when
            ticket(known)
            details(known)
            if let right = JobLossRight.of(contracts: ctx.facts.contracts, leaving: contract, lastDay: lastDay, leavesEarly: choice.leavesEarly, calendar: ctx.calendar) {
                JobLossCard(right: right)
            }
            papers
            message
            sources
        })
        .sensoryFeedback(.impact(weight: .medium), trigger: checked.count) { (old: Int, new: Int) in new > old }
        .onChange(of: choice) { save() }
        .onChange(of: grossText) { choice.grossCents = ArgentParse.cents(grossText) }
        .onChange(of: daysText) { choice.daysLeft = CongesFormat.parseDecimal(daysText) }
    }

    private func save() {
        var data: LeavingData = LeavingData.load()
        data.choices[contract.id.uuidString] = choice == LeavingChoice() ? nil : choice
        data.save()
    }

    // MARK: Quand

    @ViewBuilder
    private var when: some View {
        let asks: Bool = contract.end != nil && LeavingJob.hasTerm(contract.kind)
        PLTCard {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                if asks {
                    Picker("Départ", selection: $choice.leavesEarly.animation(.snappy)) {
                        Text("Il se termine").tag(false)
                        Text("Je pars avant").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                if contract.end == nil || choice.leavesEarly {
                    DatePicker("Dernier jour", selection: Binding<Date>(get: { lastDay }, set: { choice.lastDay = ctx.calendar.startOfDay(for: $0) }),
                               in: contract.start..., displayedComponents: .date)
                        .frame(minHeight: 44)
                }
                if contract.kind == .cdd, choice.leavesEarly, let end = contract.end {
                    PLTRow(symbol: "calendar.badge.clock", title: "Préavis si tu as un CDI", subtitle: "Jours ouvrés, à vérifier",
                           value: DonneesText.plural(LeavingJob.noticeDays(start: contract.start, end: end, calendar: ctx.calendar), "jour", "jours"), showsSeparator: false)
                }
                if contract.kind == .cdd, !choice.leavesEarly {
                    Toggle("Job pendant tes vacances", isOn: Binding<Bool>(get: { isHolidayJob }, set: { (on: Bool) in withAnimation(.snappy) { choice.isHolidayJob = on } }))
                        .frame(minHeight: 44)
                }
            }
        }
    }

    // MARK: Le détail

    /// Comme une fiche de paie : les lignes en brut font le total brut, puis le net.
    private func ticket(_ known: Sums) -> some View {
        PLTTicket(resultLabel: "Net estimé", result: net(known.pay.totalCents)) {
            PLTTicketLine(label: "Salaire de \(DonneesText.months[ctx.calendar.component(.month, from: lastDay) - 1])", value: money.about(known.pay.wageCents))
            if known.pay.bonusCents > 0 { PLTTicketLine(label: "Prime de fin, \(bonusPercent) %", value: money.about(known.pay.bonusCents)) }
            if known.pay.leaveCents > 0 {
                PLTTicketLine(label: "\(CongesFormat.days(choice.daysLeft ?? known.days.left)) de congé pas pris", value: money.about(known.pay.leaveCents))
            }
            PLTTicketLine(label: "Total brut", value: money.about(known.pay.totalCents))
        }
        .animation(.snappy, value: known.pay)
    }

    private func details(_ known: Sums) -> some View {
        PLTCard {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                ArgentField(label: "Brut touché sur tout le contrat", text: $grossText, placeholder: ArgentParse.text(cents: known.gross))
                if known.days.acquired > 0 {
                    ArgentField(label: "Jours de congé restants", text: $daysText, placeholder: CongesFormat.number(known.days.left))
                }
            }
        }
    }

    // MARK: Les papiers

    private var papers: some View {
        VStack(spacing: Theme.Spacing.m) {
            LeavingBox(checked: Set(checked)).frame(maxWidth: .infinity)
            PLTListGroup {
                ForEach(ContractRules.endChecklist, id: \.id) { (item: EndChecklistItem) in
                    let isIn: Bool = checked.contains(item.id)
                    PLTRow(symbol: isIn ? "checkmark.circle.fill" : "circle", tone: isIn ? .accent : .neutral, title: item.title,
                           showsSeparator: item.id != ContractRules.endChecklist.last?.id, action: { toggle(item.id) })
                        .accessibilityValue(isIn ? "Dans le carton" : "Pas encore")
                }
            }
        }
    }

    private func toggle(_ id: String) {
        if let index = checked.firstIndex(of: id) { checked.remove(at: index) } else { checked.append(id) }
        EndChecklistStore.save(checked, for: contract.id)
    }

    // MARK: Le message

    @ViewBuilder
    private var message: some View {
        if let text = LeavingJob.letter(kind: contract.kind, choice: choice, lastDay: lastDay, name: firstName, calendar: ctx.calendar) {
            PLTCard {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    Text(text).font(.callout).foregroundStyle(palette.textPrimary).textSelection(.enabled)
                    ShareLink("Envoyer", item: text).buttonStyle(.pltPrimary)
                }
            }
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 0) {
            ArgentNote("Estimation, à vérifier")
            CTSourceLink(source: LeavingJob.hasTerm(contract.kind) ? LeavingJob.endSource : LeavingJob.resignSource)
            CTSourceLink(source: LeavingJob.leaveSource)
        }
    }
}
