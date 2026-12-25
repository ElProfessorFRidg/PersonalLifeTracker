import SwiftUI

// Modules pay_period et pay_date.

struct ArgentPayPeriodView: View {
    var body: some View {
        ArgentScreen(title: "Période de paie") { (ctx: ArgentContext) in
            ArgentPayPeriodBody(ctx: ctx)
        }
    }
}

private struct ArgentPayPeriodBody: View {
    @Environment(AppSettings.self) private var settings
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    let ctx: ArgentContext
    @State private var data: ArgentPeriodData = ArgentPeriodData.load()

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }
    private var closingDay: Int { return data.closingDay(ctx.job.employerKey) }

    private func interval(_ offset: Int) -> DateInterval {
        return ArgentPeriod.interval(containing: ctx.now, closingDay: closingDay, offset: offset, calendar: ctx.calendar)
    }

    var body: some View {
        let current: DateInterval = interval(0)
        let estimate: ArgentEstimate = ctx.pay(current)
        let left: Int = ArgentPeriod.daysBeforeClosing(current, now: ctx.now, calendar: ctx.calendar)
        let range: String = ArgentPeriod.rangeText(current, calendar: ctx.calendar)
        let hours: String = ArgentFormat.hours(estimate.seconds)
        let closing: String = left == 0 ? "clôture ce soir" : "clôture dans \(DonneesText.plural(left, "jour", "jours"))"
        let length: Double = max(1, current.end.timeIntervalSince(current.start))
        FonctionPage(title: "Période de paie", hero: {
            ReponseHero(label: "Net estimé, " + range, value: money.about(estimate.netCents), note: "\(hours), \(closing)")
            PLTProgressTrack(fraction: ctx.now.timeIntervalSince(current.start) / length, summary: "Période en cours, \(closing)")
        }, content: {
            previousPeriod
        }, settings: {
            settingsCard
        })
    }

    private var previousPeriod: some View {
        let previous: DateInterval = interval(-1)
        let estimate: ArgentEstimate = ctx.pay(previous)
        let range: String = DonneesText.capitalized(ArgentPeriod.rangeText(previous, calendar: ctx.calendar))
        let isKnown: Bool = estimate.seconds > 0
        return PLTListGroup {
            PLTRow(title: "Période d'avant",
                   subtitle: isKnown ? range + ", " + ArgentFormat.hours(estimate.seconds) : range,
                   value: isKnown ? money.about(estimate.netCents) : "Pas de données", showsSeparator: false)
        }
    }

    private var lastDayBinding: Binding<Bool> {
        return Binding<Bool>(get: { closingDay == 0 }, set: { (on: Bool) in setClosingDay(on ? 0 : 25) })
    }

    private var dayBinding: Binding<Int> {
        return Binding<Int>(get: { closingDay == 0 ? 25 : closingDay }, set: { (day: Int) in setClosingDay(day) })
    }

    private var reminderBinding: Binding<Bool> {
        return Binding<Bool>(get: { data.reminder }, set: { (on: Bool) in
            data.reminder = on
            save()
        })
    }

    private var settingsCard: some View {
        PLTCard {
            Toggle("Clôture le dernier jour du mois", isOn: lastDayBinding)
                .frame(minHeight: 44)
            if closingDay != 0 {
                PLTStepperRow("Jour de clôture", valueText: "Le \(closingDay) du mois", value: dayBinding, in: 1...31)
            }
            ReminderToggle("Me rappeler 3 jours avant", isOn: reminderBinding, onGranted: { save() })
        }
    }

    private func setClosingDay(_ day: Int) {
        data.closingDays[ctx.job.employerKey] = day
        save()
    }

    private func save() {
        let store: JSONFileStore<ArgentPeriodData> = ArgentStore.file("pay_period")
        store.save(data)
        var reminders: [ModuleReminder] = []
        if data.reminder {
            for offset in 0..<3 {
                let period: DateInterval = interval(offset)
                let day: Date = ArgentPeriod.addDays(-4, to: period.end, calendar: ctx.calendar)
                let at: Date = ctx.calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day) ?? day
                reminders.append(ModuleReminder(key: "close\(offset)", date: at, title: "Clôture de paie dans 3 jours",
                                                body: "Vérifie tes heures avant que la fiche soit faite."))
            }
        }
        Task { await ModuleReminderScheduler.replace(moduleID: "pay_period", with: reminders) }
    }
}

struct ArgentPayDateView: View {
    var body: some View {
        ArgentScreen(title: "Date de paie") { (ctx: ArgentContext) in
            ArgentPayDateBody(ctx: ctx)
        }
    }
}

private struct ArgentPayDateBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    let ctx: ArgentContext
    @State private var data: ArgentPayDateData = ArgentPayDateData.load()
    @State private var receivedText: String = ""
    /// Premier réglage, tant qu'il n'est pas enregistré.
    @State private var draft: ArgentPayDayRule = ArgentPayDayRule()

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }
    private var rule: ArgentPayDayRule? { return data.rules[ctx.job.employerKey] }
    private var closingDay: Int { return ctx.closingDay(periodActive: modules.isActive("pay_period")) }

    var body: some View {
        if let rule = rule {
            FonctionPage(title: "Date de paie", hero: {
                nextHero(rule)
            }, content: {
                receivedCard(rule)
            }, settings: {
                settingsCard(rule)
            })
        } else {
            FonctionPage(title: "Date de paie", hero: {
                ReponseHero(label: "Quel jour es-tu payé ?", value: draft.day == 0 ? "Dernier du mois" : "Le \(draft.day)")
            }, content: {
                PLTCard {
                    PLTStepperRow("Jour du virement", valueText: draft.day == 0 ? "Dernier du mois" : "Le \(draft.day)",
                                  value: $draft.day, in: 0...31, wraps: true)
                    Picker("Mois du virement", selection: $draft.monthOffset) {
                        Text("Le mois travaillé").tag(0)
                        Text("Le mois suivant").tag(1)
                    }
                    .pickerStyle(.segmented)
                }
                Button("Enregistrer") { update(draft) }
                    .buttonStyle(.pltPrimary)
            })
        }
    }

    private func estimate(closingMonth: Date) -> ArgentEstimate {
        return ctx.pay(ArgentPeriod.interval(closingMonth: closingMonth, closingDay: closingDay, calendar: ctx.calendar))
    }

    private func nextHero(_ rule: ArgentPayDayRule) -> some View {
        let next = ArgentPayDay.next(after: ctx.now, rule: rule, calendar: ctx.calendar)
        let amount: ArgentEstimate = estimate(closingMonth: next.closingMonth)
        let month: String = ArgentPeriod.monthTitle(next.closingMonth, calendar: ctx.calendar)
        let today: Date = ctx.calendar.startOfDay(for: ctx.now)
        let left: Int = ctx.calendar.dateComponents([.day], from: today, to: ctx.calendar.startOfDay(for: next.date)).day ?? 0
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            ReponseHero(label: left > 0 ? "Virement attendu dans" : "Virement attendu",
                        value: left > 0 ? DonneesText.plural(left, "jour", "jours") : "Aujourd'hui",
                        note: ArgentFormat.date(next.date, calendar: ctx.calendar))
            PLTHeroCaption("Paie de \(month), \(money.about(amount.netCents)) net avant impôt")
        }
    }

    /// Dernier virement déjà passé.
    private func lastPayment(_ rule: ArgentPayDayRule) -> Date {
        let next = ArgentPayDay.next(after: ctx.now, rule: rule, calendar: ctx.calendar)
        if next.date <= ctx.calendar.startOfDay(for: ctx.now) { return next.closingMonth }
        return ArgentPeriod.addMonths(-1, to: next.closingMonth, calendar: ctx.calendar)
    }

    private func receivedCard(_ rule: ArgentPayDayRule) -> some View {
        let month: Date = lastPayment(rule)
        let key: String = ctx.job.employerKey + "|" + ArgentPeriod.key(month, calendar: ctx.calendar)
        let expected: Int = estimate(closingMonth: month).netCents
        let showsExpected: Bool = !hidden && expected > 0 && data.received[key] == nil
        // L'estimation reste un repère : seul un montant tapé est noté comme reçu.
        let typed: Int? = ArgentParse.cents(receivedText)
        return PLTCard {
            PLTSectionHeader(title: "Reçu pour " + ArgentPeriod.monthTitle(month, calendar: ctx.calendar))
            if let got = data.received[key] {
                Text(verbatim: receivedLine(got: got, expected: expected))
                    .font(.body.monospacedDigit())
            }
            ArgentField(label: "Montant net reçu", text: $receivedText,
                        placeholder: showsExpected ? ArgentParse.text(cents: expected) : nil)
            Button("Enregistrer le montant") {
                guard let cents = typed else { return }
                data.received[key] = cents
                receivedText = ""
                save()
            }
            .buttonStyle(.pltSecondary)
            .disabled(typed == nil)
        }
    }

    private func receivedLine(got: Int, expected: Int) -> String {
        let a: String = money.text(got)
        let b: String = money.text(expected)
        let c: String = money.text(got - expected)
        return "Reçu \(a), estimé \(b), écart \(c)."
    }

    private func binding<V>(_ keyPath: WritableKeyPath<ArgentPayDayRule, V>, _ rule: ArgentPayDayRule) -> Binding<V> {
        return Binding<V>(get: { rule[keyPath: keyPath] }, set: { (value: V) in
            var copy: ArgentPayDayRule = rule
            copy[keyPath: keyPath] = value
            update(copy)
        })
    }

    private var reminderBinding: Binding<Bool> {
        return Binding<Bool>(get: { data.reminder }, set: { (on: Bool) in
            data.reminder = on
            save()
        })
    }

    private func settingsCard(_ rule: ArgentPayDayRule) -> some View {
        PLTCard {
            PLTStepperRow("Jour du virement", valueText: rule.day == 0 ? "Dernier du mois" : "Le \(rule.day)",
                          value: binding(\.day, rule), in: 0...31, wraps: true)
            Picker("Mois du virement", selection: binding(\.monthOffset, rule)) {
                Text("Le mois travaillé").tag(0)
                Text("Le mois suivant").tag(1)
            }
            .pickerStyle(.segmented)
            Text("Si ça tombe un week-end ou un férié")
                .font(.subheadline)
            Picker("Si ça tombe un week-end ou un férié", selection: binding(\.shift, rule)) {
                Text("Avant").tag(ArgentPayShift.previous)
                Text("Le jour même").tag(ArgentPayShift.none)
                Text("Après").tag(ArgentPayShift.next)
            }
            .pickerStyle(.segmented)
            ReminderToggle("Me rappeler de vérifier le virement", isOn: reminderBinding, onGranted: { save() })
        }
    }

    private func update(_ rule: ArgentPayDayRule) {
        data.rules[ctx.job.employerKey] = rule
        save()
    }

    private func save() {
        let store: JSONFileStore<ArgentPayDateData> = ArgentStore.file("pay_date")
        store.save(data)
        var reminders: [ModuleReminder] = []
        if data.reminder, let rule = rule {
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
}
