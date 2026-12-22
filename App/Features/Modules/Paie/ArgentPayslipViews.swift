import SwiftUI

// Modules payslip_check et pay_reconciliation. Les deux lisent les mêmes fiches saisies.

struct ArgentPayslipView: View {
    var body: some View {
        ArgentScreen(title: "Fiche de paie") { (ctx: ArgentContext) in
            ArgentPayslipBody(ctx: ctx)
        }
    }
}

private struct ArgentPayslipBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    let ctx: ArgentContext
    @State private var data: ArgentPayslipData = ArgentPayslipData.load()
    @State private var offset: Int = -1
    @State private var fields: [String] = Array(repeating: "", count: 7)
    @State private var message: String = ""

    private static let labels: [String] = ["Heures payées (ex. 65,5)", "Taux horaire brut", "Salaire de base",
                                           "Total des majorations", "Total des primes", "Brut total", "Net à payer avant impôt"]

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }

    private var interval: DateInterval {
        return ArgentPeriod.interval(containing: ctx.now, closingDay: ctx.closingDay(periodActive: modules.isActive("pay_period")),
                                     offset: offset, calendar: ctx.calendar)
    }

    private var month: Date { return ArgentPeriod.closingMonth(of: interval, calendar: ctx.calendar) }
    private var key: String { return ctx.job.employerKey + "|" + ArgentPeriod.key(month, calendar: ctx.calendar) }

    var body: some View {
        Stepper("Fiche de " + ArgentPeriod.monthTitle(month, calendar: ctx.calendar), value: $offset, in: -24...0)
            .frame(minHeight: 44)
        ArgentNote("Période " + ArgentPeriod.rangeText(interval, calendar: ctx.calendar) + ". Recopie seulement les lignes que tu veux vérifier.")
        results
        form
        draft
        ArgentNote("La fiche peut suivre des règles d'entreprise que je ne connais pas. Aucun conseil juridique : voir service-public.fr et code.travail.gouv.fr.")
    }

    private var checks: [ArgentSlipLine] {
        guard let slip = data.slips[key] else { return [] }
        let day: Date = ArgentPeriod.addDays(-1, to: interval.end, calendar: ctx.calendar)
        // SMIC du début de période : une hausse en cours de mois ne doit pas créer une fausse alerte.
        return ArgentPayslipCheck.lines(
            slip: slip, expected: ctx.estimate(interval), expectedRate: ctx.job.rate(on: day, calendar: ctx.calendar),
            smic: SmicReference.hourlyGross(on: interval.start, calendar: ctx.calendar), rules: ctx.config.rules,
            money: { (cents: Int) -> String in money.text(cents) })
    }

    private func slipText(_ line: ArgentSlipLine) -> String {
        let head: String = "Fiche \(line.paid), estimé \(line.expected)"
        return line.detail.isEmpty ? head : "\(head). \(line.detail)"
    }

    @ViewBuilder
    private var results: some View {
        let lines: [ArgentSlipLine] = checks
        if !lines.isEmpty {
            PLTListGroup {
                ForEach(lines, id: \.label) { (line: ArgentSlipLine) in
                    PLTRow(symbol: line.status == .match ? "checkmark.circle" : "exclamationmark.triangle",
                           tone: line.status == .likely ? .danger : .accent,
                           title: line.label + " : " + line.status.title,
                           subtitle: slipText(line))
                }
            }
        }
    }

    private var form: some View {
        PLTCard {
            ForEach(0..<ArgentPayslipBody.labels.count, id: \.self) { (i: Int) in
                ArgentField(label: ArgentPayslipBody.labels[i], text: $fields[i])
            }
            Button("Comparer") { compare() }
                .buttonStyle(.pltPrimary)
        }
        .onAppear { fill() }
        .onChange(of: offset) { _, _ in fill() }
    }

    @ViewBuilder
    private var draft: some View {
        if !message.isEmpty && !hidden {
            PLTCard {
                PLTSectionHeader(title: "Message pour ton employeur")
                TextEditor(text: $message)
                    .frame(minHeight: 180)
                    .accessibilityLabel("Message modifiable")
                ShareLink("Partager le message", item: message)
                    .frame(minHeight: 44)
                ArgentNote("Rien n'est envoyé sans toi. Le relevé d'heures se partage depuis l'écran Paie.")
            }
        }
    }

    private func fill() {
        let slip: ArgentPayslip = data.slips[key] ?? ArgentPayslip()
        let hours: String = slip.paidMinutes.map { String(format: "%.2f", Double($0) / 60).replacingOccurrences(of: ".", with: ",") } ?? ""
        let rate: String = slip.rate.map { String($0).replacingOccurrences(of: ".", with: ",") } ?? ""
        fields = [hours, rate, ArgentParse.text(cents: slip.baseCents), ArgentParse.text(cents: slip.majorationCents),
                  ArgentParse.text(cents: slip.premiumCents), ArgentParse.text(cents: slip.grossCents),
                  ArgentParse.text(cents: slip.netCents)]
        refreshMessage()
    }

    private func compare() {
        var slip: ArgentPayslip = ArgentPayslip()
        slip.paidMinutes = ArgentParse.minutes(fields[0])
        slip.rate = PayCalculator.parseAmount(fields[1]).map { PayMath.double($0) }
        slip.baseCents = ArgentParse.cents(fields[2])
        slip.majorationCents = ArgentParse.cents(fields[3])
        slip.premiumCents = ArgentParse.cents(fields[4])
        slip.grossCents = ArgentParse.cents(fields[5])
        slip.netCents = ArgentParse.cents(fields[6])
        data.slips[key] = slip.isEmpty ? nil : slip
        let store: JSONFileStore<ArgentPayslipData> = ArgentStore.file("payslip_check")
        store.save(data)
        refreshMessage()
    }

    private func refreshMessage() {
        message = ArgentPayslipCheck.message(month: ArgentPeriod.monthTitle(month, calendar: ctx.calendar), lines: checks) ?? ""
    }
}

struct ArgentReconciliationView: View {
    var body: some View {
        ArgentScreen(title: "Heures payées") { (ctx: ArgentContext) in
            ArgentReconciliationBody(ctx: ctx)
        }
    }
}

private struct ArgentReconciliationBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    @AppStorage("plt.pay_reconciliation.months") private var monthsNeeded: Int = 2
    @AppStorage("plt.pay_reconciliation.hours") private var thresholdHours: Int = 1
    let ctx: ArgentContext
    @State private var data: ArgentPayslipData = ArgentPayslipData.load()
    @State private var paidText: String = ""
    @State private var offset: Int = -1

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }
    private var closingDay: Int { return ctx.closingDay(periodActive: modules.isActive("pay_period")) }

    private func interval(_ back: Int) -> DateInterval {
        return ArgentPeriod.interval(containing: ctx.now, closingDay: closingDay, offset: back, calendar: ctx.calendar)
    }

    private func key(_ month: Date) -> String {
        return ctx.job.employerKey + "|" + ArgentPeriod.key(month, calendar: ctx.calendar)
    }

    /// Les 6 dernières périodes terminées, de la plus ancienne à la plus récente.
    private var rows: [ArgentReconciliationRow] {
        guard let contract = ctx.job.contract else { return [] }
        var out: [ArgentReconciliationRow] = []
        for back in stride(from: -6, through: -1, by: 1) {
            let period: DateInterval = interval(back)
            if period.end <= contract.start { continue }
            let month: Date = ArgentPeriod.closingMonth(of: period, calendar: ctx.calendar)
            let quota: Int = ArgentReconciliation.contractMinutes(weeklyHours: contract.weeklyHours, interval: period,
                                                                  start: contract.start, end: contract.end, calendar: ctx.calendar)
            out.append(ArgentReconciliationRow(key: key(month), title: ArgentPeriod.monthTitle(month, calendar: ctx.calendar),
                                               contractMinutes: quota, doneMinutes: ctx.estimate(period).seconds / 60,
                                               paidMinutes: data.slips[key(month)]?.paidMinutes))
        }
        return out
    }

    private func hoursText(_ row: ArgentReconciliationRow) -> String {
        let contract: String = Formatting.duration(minutes: row.contractMinutes)
        let done: String = Formatting.duration(minutes: row.doneMinutes)
        var paid: String = "à saisir"
        if let minutes = row.paidMinutes { paid = Formatting.duration(minutes: minutes) }
        return "Contrat \(contract), fait \(done), payé \(paid)"
    }

    var body: some View {
        let list: [ArgentReconciliationRow] = rows
        let total: Int = ArgentReconciliation.totalGapMinutes(list)
        ArgentHeadline(label: "Écart cumulé, fait moins payé", value: signed(total), note: note(total))
        warning(list)
        PLTListGroup {
            ForEach(list, id: \.key) { (row: ArgentReconciliationRow) in
                PLTRow(title: row.title,
                       subtitle: hoursText(row),
                       value: row.gapMinutes.map { signed($0) })
            }
        }
        entry
        dossier(list)
        ArgentNote("Contrat : heures par semaine ramenées au nombre de jours. Les congés, reports et lissages ne sont pas pris en compte : un écart peut être normal.")
    }

    private func signed(_ minutes: Int) -> String {
        return (minutes > 0 ? "+" : (minutes < 0 ? "-" : "")) + Formatting.duration(minutes: abs(minutes))
    }

    private func note(_ minutes: Int) -> String {
        guard let rate = ctx.job.rate(on: ctx.now, calendar: ctx.calendar), minutes != 0 else {
            return "Sur les mois dont tu as saisi les heures payées."
        }
        let cents: Int = PayMath.roundedCents(Decimal(abs(minutes)) * rate / 60)
        return "Environ " + money.text(cents) + " brut, " + (minutes > 0 ? "peut-être pas payés." : "peut-être payés en trop.")
    }

    @ViewBuilder
    private func warning(_ list: [ArgentReconciliationRow]) -> some View {
        let sign: Int = ArgentReconciliation.persistentSign(list, months: monthsNeeded, thresholdMinutes: thresholdHours * 60)
        if sign != 0 {
            PLTBanner(kind: .warning, title: sign > 0 ? "Écart qui dure : heures peut-être non payées" : "Écart qui dure : trop-perçu possible",
                      message: "À vérifier avec ton employeur, il peut y avoir une règle que je ne connais pas.")
        }
    }

    private var entry: some View {
        let month: Date = ArgentPeriod.closingMonth(of: interval(offset), calendar: ctx.calendar)
        return PLTCard {
            Stepper("Mois : " + ArgentPeriod.monthTitle(month, calendar: ctx.calendar), value: $offset, in: -6 ... -1)
                .frame(minHeight: 44)
            ArgentField(label: "Heures payées sur la fiche", text: $paidText)
            Button("Enregistrer les heures") { savePaid(month) }
                .buttonStyle(.pltPrimary)
                .disabled(ArgentParse.minutes(paidText) == nil)
            Stepper("Alerte après \(monthsNeeded) mois de suite", value: $monthsNeeded, in: 1...6)
                .frame(minHeight: 44)
            Stepper("Seuil : \(thresholdHours) h par mois", value: $thresholdHours, in: 0...20)
                .frame(minHeight: 44)
        }
    }

    private func savePaid(_ month: Date) {
        guard let minutes = ArgentParse.minutes(paidText) else { return }
        var slip: ArgentPayslip = data.slips[key(month)] ?? ArgentPayslip()
        slip.paidMinutes = minutes
        data.slips[key(month)] = slip
        paidText = ""
        let store: JSONFileStore<ArgentPayslipData> = ArgentStore.file("payslip_check")
        store.save(data)
    }

    @ViewBuilder
    private func dossier(_ list: [ArgentReconciliationRow]) -> some View {
        let known: [ArgentReconciliationRow] = list.filter { $0.paidMinutes != nil }
        if !known.isEmpty {
            ShareLink("Partager le tableau et un message", item: dossierText(known))
                .frame(minHeight: 44)
        }
    }

    private func dossierText(_ list: [ArgentReconciliationRow]) -> String {
        var text: String = "Bonjour,\n\nJe compare mes heures avec mes fiches de paie et j'aimerais comprendre ces écarts :\n"
        for r in list {
            text += "- \(r.title) : fait \(Formatting.duration(minutes: r.doneMinutes)), payé "
                + "\(Formatting.duration(minutes: r.paidMinutes ?? 0)), écart \(signed(r.gapMinutes ?? 0))\n"
        }
        return text + "\nÉcart cumulé : \(signed(ArgentReconciliation.totalGapMinutes(list))). Il y a peut-être une règle que je ne connais pas.\nMerci d'avance."
    }
}
