import SwiftUI

/// Module until_payday : ton solde, moins ce qui part tout seul, partagé jusqu'au prochain virement. Et les virements reçus (pay_date).
struct UntilPaydayView: View {
    var body: some View {
        ArgentScreen(title: "Jusqu'à la paie", needsRate: false) { (ctx: ArgentContext) in UntilPaydayBody(ctx: ctx) }
    }
}

private struct UntilPaydayBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    let ctx: ArgentContext

    @State private var data: UntilPaydayData = UntilPaydayData.load()
    @State private var payDates: ArgentPayDateData = ArgentPayDateData.load()
    @State private var draft: ArgentPayDayRule = ArgentPayDayRule()
    @State private var typed: String = ""
    @State private var keepText: String = ""
    @FocusState private var isTyping: Bool

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }
    private var rule: ArgentPayDayRule? { return payDates.rules[ctx.job.employerKey] }

    var body: some View {
        if let rule = rule {
            let plan: UntilPayday.Plan? = UntilPayday.plan(data, rule: rule, subscriptions: SubscriptionsData.load(), expenses: ArgentExpensesData.load().expenses, now: Date(), calendar: ctx.calendar)
            FonctionPage(title: "Jusqu'à la paie", hero: {
                hero(plan, rule: rule)
            }, content: {
                balanceCard(plan)
                if let plan = plan {
                    if plan.free < 0 { help }
                    leaving(plan)
                    toGiveBack
                }
                if ctx.job.hasRate { receivedCard(rule).id("pay_date") }
            }, settings: {
                keepCard
                payDayCard(rule)
            })
            .onChange(of: data) { (_: UntilPaydayData, value: UntilPaydayData) in value.save() }
            .sensoryFeedback(.success, trigger: data.at)
        } else {
            FonctionPage(title: "Jusqu'à la paie", hero: {
                ReponseHero(label: "Quel jour tombe ta paie ?", value: draft.day == 0 ? "Dernier du mois" : "Le \(draft.day)")
            }, content: {
                PLTCard { dayPicker(day: $draft.day, monthOffset: $draft.monthOffset) }
                Button("Enregistrer") { saveRule(draft) }
                    .buttonStyle(.pltPrimary)
            })
        }
    }

    @ViewBuilder
    private func dayPicker(day: Binding<Int>, monthOffset: Binding<Int>) -> some View {
        PLTMonthDayGrid("Jour du virement", day: day)
        Picker("Mois du virement", selection: monthOffset) {
            Text("Le mois travaillé").tag(0)
            Text("Le mois suivant").tag(1)
        }
        .pickerStyle(.segmented)
    }

    private func payDayCard(_ rule: ArgentPayDayRule) -> some View {
        PLTCard {
            Text("Jour du virement").font(.subheadline)
            dayPicker(day: Binding<Int>(get: { rule.day }, set: { (value: Int) in
                var next: ArgentPayDayRule = rule
                next.day = value
                saveRule(next)
            }), monthOffset: Binding<Int>(get: { rule.monthOffset }, set: { (value: Int) in
                var next: ArgentPayDayRule = rule
                next.monthOffset = value
                saveRule(next)
            }))
            Text("Si ça tombe un week-end ou un férié").font(.subheadline)
            Picker("Si ça tombe un week-end ou un férié", selection: Binding<ArgentPayShift>(get: { rule.shift }, set: { (value: ArgentPayShift) in
                var next: ArgentPayDayRule = rule
                next.shift = value
                saveRule(next)
            })) {
                Text("Avant").tag(ArgentPayShift.previous)
                Text("Le jour même").tag(ArgentPayShift.none)
                Text("Après").tag(ArgentPayShift.next)
            }
            .pickerStyle(.segmented)
            ReminderToggle("Me rappeler de vérifier le virement", isOn: Binding<Bool>(get: { payDates.reminder }, set: { (on: Bool) in
                payDates.reminder = on
                savePayDates()
            }), onGranted: { savePayDates() })
        }
    }

    private func saveRule(_ rule: ArgentPayDayRule) {
        payDates.rules[ctx.job.employerKey] = rule
        savePayDates()
    }

    private func savePayDates() {
        let store: JSONFileStore<ArgentPayDateData> = ArgentStore.file("pay_date")
        store.save(payDates)
        var reminders: [ModuleReminder] = []
        if payDates.reminder, let rule = rule {
            let first = ArgentPayDay.next(after: ctx.now, rule: rule, calendar: ctx.calendar)
            for i in 0..<3 {
                let month: Date = ArgentPeriod.addMonths(i, to: first.closingMonth, calendar: ctx.calendar)
                let day: Date = ArgentPayDay.date(closingMonth: month, rule: rule, calendar: ctx.calendar)
                let at: Date = ctx.calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day) ?? day
                reminders.append(ModuleReminder(key: "pay\(i)", date: at, title: "Vérifie ton virement",
                                                body: "Ta paie est attendue aujourd'hui."))
            }
        }
        Task { await ModuleReminderScheduler.replace(moduleID: "pay_date", with: reminders) }
    }

    // MARK: Les virements

    private func estimate(closingMonth: Date) -> ArgentEstimate {
        return ctx.pay(ArgentPeriod.interval(closingMonth: closingMonth, closingDay: ctx.closingDay(periodActive: modules.isActive("pay_period")), calendar: ctx.calendar))
    }

    private func receivedCard(_ rule: ArgentPayDayRule) -> some View {
        let next = ArgentPayDay.next(after: ctx.now, rule: rule, calendar: ctx.calendar)
        // Dernier virement déjà passé.
        let last: Date = next.date <= ctx.calendar.startOfDay(for: ctx.now) ? next.closingMonth : ArgentPeriod.addMonths(-1, to: next.closingMonth, calendar: ctx.calendar)
        let months: [PaidMonth] = PaidMonths.list(received: payDates.received, employerKey: ctx.job.employerKey, last: last, calendar: ctx.calendar) { (month: Date) -> Int in
            estimate(closingMonth: month).netCents
        }
        let year: Int = ctx.calendar.component(.year, from: ctx.now)
        let total: Int = PaidMonths.yearTotal(received: payDates.received, employerKey: ctx.job.employerKey, year: year)
        let coming: Int = estimate(closingMonth: next.closingMonth).netCents
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Paies reçues", value: total > 0 ? "\(money.text(total)) en \(String(year))" : nil)
            // Rien de fait dans ce mois-là : pas de « 0 € » à annoncer.
            if coming > 0 {
                PLTListGroup {
                    PLTRow(title: "Prochaine, \(ArgentPeriod.monthTitle(next.closingMonth, calendar: ctx.calendar))", value: money.about(coming), showsSeparator: false)
                }
            }
            PaidMonthsCard(months: months, calendar: ctx.calendar, money: money) { (key: String, cents: Int) in
                withAnimation(.snappy) { payDates.received[key] = cents }
                savePayDates()
            }
        }
    }

    // MARK: La réponse

    @ViewBuilder
    private func hero(_ plan: UntilPayday.Plan?, rule: ArgentPayDayRule) -> some View {
        if let plan = plan {
            let left: String = "Paie \(DonneesText.day(plan.payday, calendar: ctx.calendar)), dans \(DonneesText.plural(plan.days.count, "jour", "jours"))"
            if plan.free < 0 {
                PLTHeroCaption("Il manque")
                PLTHeroFigure(money.text(-plan.free))
                PLTHeroCaption(plan.lastHeld.map { "Ça tient jusqu'au \(DonneesText.day($0.date, calendar: ctx.calendar))" } ?? "Il faut trouver un peu avant la paie")
            } else {
                PLTHeroFigure(money.text(plan.perDay), suffix: "par jour")
            }
            PLTHeroCaption(left)
            PaydayPath(days: plan.days, calendar: ctx.calendar)
                .padding(.top, Theme.Spacing.s)
        } else {
            ToolHeadline("T'as combien sur ton compte ?")
            PLTHeroCaption("Paie \(DonneesText.day(UntilPayday.payday(rule: rule, now: ctx.now, calendar: ctx.calendar), calendar: ctx.calendar))")
        }
    }

    // MARK: Le solde

    private func balanceCard(_ plan: UntilPayday.Plan?) -> some View {
        let cents: Int? = ArgentParse.cents(typed)
        return PLTCard {
            ArgentField(label: "Sur ton compte", text: $typed, placeholder: hidden ? "••••" : (plan?.balance ?? data.cents).map { ArgentParse.text(cents: max(0, $0)) })
                .focused($isTyping)
            if !typed.isEmpty {
                Button("C'est noté") { note(cents) }
                    .buttonStyle(.pltPrimary)
                    .disabled(cents == nil)
                    .transition(.opacity)
            } else if let plan = plan {
                HStack(spacing: Theme.Spacing.s) {
                    ForEach([500, 1_000, 2_000], id: \.self) { (amount: Int) in
                        Button { spend(amount, plan: plan) } label: {
                            Text("\u{2212}\(amount / 100) €")
                                .font(.headline.monospacedDigit())
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.pltSecondary)
                        .accessibilityLabel("Dépensé \(amount / 100) euros")
                    }
                }
            }
        }
        .animation(.snappy(duration: 0.2), value: typed.isEmpty)
    }

    private func note(_ cents: Int?) {
        guard let cents = cents else { return }
        withAnimation(.snappy) {
            data.cents = cents
            data.at = Date()
        }
        typed = ""
        isTyping = false
    }

    private func spend(_ cents: Int, plan: UntilPayday.Plan) {
        guard SessionControls.acceptsTap() else { return }
        let before: UntilPaydayData = data
        withAnimation(.snappy) { data = UntilPayday.spent(cents, plan: plan, data: data, now: Date()) }
        undoCenter?.register(message: "\(cents / 100) € dépensés") {
            $data.undo {
                $0.cents = before.cents
                $0.at = before.at
            }
        }
    }

    private var keepCard: some View {
        PLTCard {
            ArgentField(label: "À garder sur le compte", text: $keepText, placeholder: ArgentParse.text(cents: data.keep))
                .onChange(of: keepText) { (_: String, text: String) in if let cents = ArgentParse.cents(text) { data.keep = cents } }
        }
    }

    // MARK: Ce qui part

    @ViewBuilder
    private func leaving(_ plan: UntilPayday.Plan) -> some View {
        let list: [(date: Date, item: Subscription)] = plan.days.flatMap { (day: UntilPayday.Day) in day.leaving.map { (date: day.date, item: $0) } }
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Part avant la paie", value: plan.leaving > 0 ? money.text(plan.leaving) : nil)
            PLTListGroup {
                ForEach(list.indices, id: \.self) { (index: Int) in
                    PLTRow(title: list[index].item.name, subtitle: DonneesText.capitalized(DonneesText.nearDay(list[index].date, calendar: ctx.calendar)), value: money.text(list[index].item.cents))
                }
                NavigationLink {
                    PLTLazyScreen { SubscriptionsView() }
                } label: {
                    PLTRow(symbol: "repeat.circle.fill", title: "Mes abonnements", showsChevron: true, showsSeparator: false)
                }
                .buttonStyle(.pltRow)
                .simultaneousGesture(TapGesture().onEnded { turnOn(Subscriptions.moduleID) })
            }
        }
    }

    /// Ce que tu dois à quelqu'un : pas compté dans « par jour », personne n'a donné de date.
    @ViewBuilder
    private var toGiveBack: some View {
        let people: [Debts.Person] = Debts.people(DebtsData.load()).filter { !$0.isOwed }
        if !people.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "À rendre")
                PLTListGroup {
                    ForEach(people.indices, id: \.self) { (index: Int) in
                        NavigationLink {
                            PLTLazyScreen { DebtsView() }
                        } label: {
                            PLTRow(title: DonneesText.capitalized(people[index].name), value: money.text(people[index].amount), showsChevron: true, showsSeparator: index < people.count - 1)
                        }
                        .buttonStyle(.pltRow)
                    }
                }
            }
        }
    }

    // MARK: Pour tenir

    private var help: some View {
        let owed: [Debts.Person] = Array(Debts.people(DebtsData.load()).filter { $0.isOwed }.prefix(3))
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Pour tenir")
            PLTListGroup {
                ForEach(owed) { (person: Debts.Person) in
                    ShareLink(item: Debts.message(person) { ArgentMoney(settings: settings, hidden: false).text($0) }) {
                        PLTRow(symbol: "paperplane.fill", title: "Relancer \(Debts.inside(person.name))", value: money.text(person.amount))
                    }
                    .buttonStyle(.pltRow)
                }
                NavigationLink {
                    PLTLazyScreen { WorkMessageView(kind: .advance) }
                } label: {
                    PLTRow(symbol: "eurosign.circle.fill", title: "Demander un acompte", showsChevron: true)
                }
                .buttonStyle(.pltRow)
                .simultaneousGesture(TapGesture().onEnded { turnOn("work_messages") })
                NavigationLink {
                    PLTLazyScreen { WorkMessageView(kind: .moreHours) }
                } label: {
                    PLTRow(symbol: "clock.fill", title: "Demander plus d'heures", showsChevron: true, showsSeparator: false)
                }
                .buttonStyle(.pltRow)
                .simultaneousGesture(TapGesture().onEnded { turnOn("work_messages") })
            }
        }
    }

    private func turnOn(_ id: String) { if !modules.isActive(id) { modules.setEnabled(id, true) } }
}
