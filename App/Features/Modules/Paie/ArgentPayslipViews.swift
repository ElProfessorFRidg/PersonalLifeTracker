import SwiftData
import SwiftUI
import UIKit

// Modules payslip_check et pay_reconciliation. Les deux lisent les mêmes fiches saisies.

struct ArgentPayslipView: View {
    /// Fiche déjà lue ailleurs : partagée avec l'app, ou donnée à l'import de planning.
    var received: PayslipReading? = nil

    var body: some View {
        ArgentScreen(title: "Vérifier ma fiche", payslip: received) { (ctx: ArgentContext) in
            ArgentPayslipBody(ctx: ctx, received: received)
        }
    }
}

private struct ArgentPayslipBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    let ctx: ArgentContext
    let received: PayslipReading?
    @State private var data: ArgentPayslipData = ArgentPayslipData.load()
    @State private var offset: Int = -1
    @State private var hasReceived: Bool = false
    @State private var fields: [String] = Array(repeating: "", count: 7)
    @State private var message: String = ""
    @State private var showsMore: Bool = false
    @State private var isReading: Bool = false
    /// Ce que la photo a donné, posé dans les champs du bon mois.
    @State private var read: PayslipReading? = nil

    private static let labels: [String] = ["Heures payées", "Taux horaire brut", "Salaire de base",
                                           "Total des majorations", "Total des primes", "Brut total", "Net à payer avant impôt"]

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }

    private var interval: DateInterval {
        return ArgentPeriod.interval(containing: ctx.now, closingDay: ctx.closingDay(periodActive: modules.isActive("pay_period")),
                                     offset: offset, calendar: ctx.calendar)
    }

    private var month: Date { return ArgentPeriod.closingMonth(of: interval, calendar: ctx.calendar) }
    private var key: String { return ctx.job.employerKey + "|" + ArgentPeriod.key(month, calendar: ctx.calendar) }

    var body: some View {
        let lines: [ArgentSlipLine] = checks
        let gaps: Int = lines.filter { $0.status != .match }.count
        let verdict: String = gaps == 0 ? "Tout correspond" : DonneesText.plural(gaps, "écart", "écarts")
        FonctionPage(title: "Vérifier ma fiche", hero: {
            ReponseHero(label: "Fiche contre estimation", value: lines.isEmpty ? "À comparer" : verdict)
            DOPeriodNav(title: DonneesText.capitalized(ArgentPeriod.monthTitle(month, calendar: ctx.calendar)),
                        previousLabel: "Fiche précédente", nextLabel: "Fiche suivante",
                        canGoBack: offset > -24, canGoForward: offset < 0) { (delta: Int) in
                offset = min(0, max(-24, offset + delta))
            }
        }, content: {
            results(lines)
            form
            draft
            ArgentNote("Estimation, pas un conseil juridique. Ton entreprise peut avoir ses propres règles.")
        })
    }

    private var checks: [ArgentSlipLine] {
        guard let slip = data.slips[key] else { return [] }
        let day: Date = ArgentPeriod.addDays(-1, to: interval.end, calendar: ctx.calendar)
        // SMIC du début de période : une hausse en cours de mois ne doit pas créer une fausse alerte.
        return ArgentPayslipCheck.lines(
            slip: slip, expected: ctx.pay(interval, slips: data), expectedRate: ctx.job.rate(on: day, calendar: ctx.calendar),
            smic: SmicReference.hourlyGross(on: interval.start, calendar: ctx.calendar), rules: ctx.config.rules,
            money: { (cents: Int) -> String in money.text(cents) })
    }

    private func slipText(_ line: ArgentSlipLine) -> String {
        let head: String = "Fiche \(line.paid), estimé \(line.expected)"
        return line.detail.isEmpty ? head : "\(head). \(line.detail)"
    }

    @ViewBuilder
    private func results(_ lines: [ArgentSlipLine]) -> some View {
        if !lines.isEmpty {
            PLTListGroup {
                ForEach(lines, id: \.label) { (line: ArgentSlipLine) in
                    PLTRow(symbol: line.status == .match ? "checkmark.circle" : "exclamationmark.triangle",
                           tone: line.status == .likely ? .danger : .accent,
                           title: line.label + " : " + line.status.title,
                           subtitle: slipText(line), showsSeparator: line.label != lines.last?.label)
                }
            }
        }
    }

    private var form: some View {
        PLTCard {
            ImageSourceButtons(isBusy: isReading) { (images: [UIImage]) in load(images) }
            if let read = read {
                ToolNote(read.isEmpty ? "Rien de lisible sur cette fiche." : "Lu sur la fiche, à vérifier.")
                if let rate = newRate(read), let contract = ctx.job.contract {
                    Button(hidden ? "Prendre le taux de la fiche" : "Prendre le taux de la fiche, \(ArgentFormat.rate(rate) ?? "")") {
                        _ = PaieTauxActions.save([PayRateEntry(effectiveDate: max(contract.start, interval.start), hourlyGross: rate)],
                                                 note: "Fiche de paie", editing: nil, contractUID: contract.id, context: context, undo: undoCenter)
                    }
                    .buttonStyle(.pltSecondary)
                }
            }
            field(0)
            field(5)
            field(6)
            DisclosureGroup("Plus de lignes", isExpanded: $showsMore) {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    ForEach(1..<5, id: \.self) { (i: Int) in
                        field(i)
                    }
                }
                .padding(.top, Theme.Spacing.s)
            }
            .frame(minHeight: 44)
            Button("Comparer") { compare() }
                .buttonStyle(.pltPrimary)
                .disabled(data.slips[key] == nil && fields.allSatisfy { $0.isEmpty })
        }
        .onAppear {
            fill()
            if hasReceived { return }
            hasReceived = true
            if let received = received { use(received) }
        }
        .onChange(of: offset) { _, _ in fill() }
    }

    /// Taux de la fiche quand il n'est pas celui que l'app connaît pour ce mois.
    private func newRate(_ found: PayslipReading) -> Decimal? {
        guard let rate = found.hourlyRate.map({ PayMath.decimal($0) }) else { return nil }
        let day: Date = ArgentPeriod.addDays(-1, to: interval.end, calendar: ctx.calendar)
        return ctx.job.rate(on: day, calendar: ctx.calendar) == rate ? nil : rate
    }

    private func load(_ images: [UIImage]) {
        if images.isEmpty { return }
        isReading = true
        Task { @MainActor in
            let found: PayslipReading = await PayslipPhotoService.read(images)
            isReading = false
            use(found)
        }
    }

    private func use(_ found: PayslipReading) {
        read = found
        if found.isEmpty { return }
        let target: Int? = (-24...0).first { (back: Int) -> Bool in isMonth(of: found, offset: back) }
        if let target = target, target != offset {
            // Le changement de mois remplit les champs avec la fiche lue.
            offset = target
        } else {
            // Mois illisible ou trop ancien : la fiche va dans le mois affiché.
            if target == nil { read?.month = nil }
            fill()
        }
    }

    private func isMonth(of reading: PayslipReading, offset back: Int) -> Bool {
        guard let year = reading.year, let wanted = reading.month else { return false }
        let period: DateInterval = ArgentPeriod.interval(containing: ctx.now, closingDay: ctx.closingDay(periodActive: modules.isActive("pay_period")),
                                                         offset: back, calendar: ctx.calendar)
        let parts: DateComponents = ctx.calendar.dateComponents([.year, .month], from: ArgentPeriod.closingMonth(of: period, calendar: ctx.calendar))
        return parts.year == year && parts.month == wanted
    }

    /// Le grisé est l'estimation de l'app. Une ligne laissée vide n'est pas comparée.
    private func field(_ i: Int) -> some View {
        ArgentField(label: ArgentPayslipBody.labels[i], text: $fields[i], placeholder: estimateText(i))
    }

    private func estimateText(_ i: Int) -> String? {
        let e: ArgentEstimate = ctx.pay(interval, slips: data)
        if e.seconds == 0 { return "Pas d'estimation" }
        if i == 0 { return "≈ " + ArgentFormat.decimalHours(minutes: e.seconds / 60) }
        if hidden { return "••••" }
        let cents: Int
        switch i {
        case 1:
            let day: Date = ArgentPeriod.addDays(-1, to: interval.end, calendar: ctx.calendar)
            return ArgentFormat.rate(ctx.job.rate(on: day, calendar: ctx.calendar))
        case 2: cents = e.baseGrossCents
        case 3: cents = e.majorationCents
        case 4: cents = e.premiumGrossCents + e.premiumNetCents
        case 5: cents = e.grossCents
        default: cents = e.netCents
        }
        return "≈ " + ArgentParse.text(cents: cents)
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
            }
        }
    }

    private func fill() {
        var slip: ArgentPayslip = data.slips[key] ?? ArgentPayslip()
        if let found = read, !found.isEmpty, found.month == nil || isMonth(of: found, offset: offset) { slip = found.slip }
        let hours: String = slip.paidMinutes.map { ArgentFormat.decimalHours(minutes: $0) } ?? ""
        let rate: String = slip.rate.map { String($0).replacingOccurrences(of: ".", with: ",") } ?? ""
        fields = [hours, rate, ArgentParse.text(cents: slip.baseCents), ArgentParse.text(cents: slip.majorationCents),
                  ArgentParse.text(cents: slip.premiumCents), ArgentParse.text(cents: slip.grossCents),
                  ArgentParse.text(cents: slip.netCents)]
        if fields[1...4].contains(where: { !$0.isEmpty }) { showsMore = true }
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
        read = nil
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
    @State private var isTyping: Bool = false
    @State private var offset: Int = -1

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }
    private var closingDay: Int { return ctx.closingDay(periodActive: modules.isActive("pay_period")) }

    private func interval(_ back: Int) -> DateInterval {
        return ArgentPeriod.interval(containing: ctx.now, closingDay: closingDay, offset: back, calendar: ctx.calendar)
    }

    private func key(_ month: Date) -> String {
        return ctx.job.employerKey + "|" + ArgentPeriod.key(month, calendar: ctx.calendar)
    }

    private var isMonthly: Bool {
        return ctx.isMonthly(data)
    }

    /// Les 6 dernières périodes terminées, de la plus ancienne à la plus récente.
    private var rows: [ArgentReconciliationRow] {
        guard let contract = ctx.job.contract else { return [] }
        var out: [ArgentReconciliationRow] = []
        for back in stride(from: -6, through: -1, by: 1) {
            let period: DateInterval = interval(back)
            if period.end <= contract.start { continue }
            let month: Date = ArgentPeriod.closingMonth(of: period, calendar: ctx.calendar)
            let quota: Int? = ArgentReconciliation.contractMinutes(weeklyHours: contract.weeklyHours, interval: period,
                                                                   start: contract.start, end: contract.end, calendar: ctx.calendar)
            out.append(ArgentReconciliationRow(key: key(month), title: ArgentPeriod.monthTitle(month, calendar: ctx.calendar),
                                               contractMinutes: quota, doneMinutes: ctx.estimate(period).seconds / 60,
                                               dueMinutes: ctx.pay(period, slips: data).seconds / 60,
                                               paidMinutes: data.slips[key(month)]?.paidMinutes))
        }
        return out
    }

    private func hoursText(_ row: ArgentReconciliationRow) -> String {
        let paid: String? = row.paidMinutes.map { "payé " + Formatting.duration(minutes: $0) }
        if !row.hasData { return ["Pas de données", paid].compactMap { $0 }.joined(separator: ", ") }
        let contract: String? = row.contractMinutes.map { "contrat " + Formatting.duration(minutes: $0) }
        let done: String = "fait " + Formatting.duration(minutes: row.doneMinutes)
        return DonneesText.capitalized([contract, done, paid ?? "payé à saisir"].compactMap { $0 }.joined(separator: ", "))
    }

    var body: some View {
        let list: [ArgentReconciliationRow] = rows
        let isReady: Bool = list.contains(where: { $0.gapMinutes != nil })
        let total: Int = ArgentReconciliation.totalGapMinutes(list)
        let recent: [ArgentReconciliationRow] = Array(list.reversed())
        FonctionPage(title: "Heures payées", hero: {
            ReponseHero(label: isMonthly ? "Écart cumulé, dû moins payé" : "Écart cumulé, fait moins payé", value: isReady ? signed(total) : "Aucun mois à comparer",
                        note: isReady ? note(total) : nil)
        }, content: {
            warning(list)
            months(recent)
            entry
            dossier(list)
            ArgentNote("Congés et lissages non comptés : un écart peut être normal.")
        }, settings: {
            alertCard
        })
    }

    @ViewBuilder
    private func months(_ recent: [ArgentReconciliationRow]) -> some View {
        if !recent.isEmpty {
            PLTListGroup {
                ForEach(Array(recent.enumerated()), id: \.element.key) { (index: Int, row: ArgentReconciliationRow) in
                    // Du plus récent au plus ancien : la première ligne est la période d'avant, -1.
                    PLTRow(title: DonneesText.capitalized(row.title), subtitle: hoursText(row), value: row.gapMinutes.map { signed($0) } ?? "Saisir",
                           showsSeparator: row.key != recent.last?.key, isValuePlaceholder: row.gapMinutes == nil) {
                        if offset != -(index + 1) { paidText = "" }
                        offset = -(index + 1)
                        isTyping = true
                    }
                }
            }
        }
    }

    private var alertCard: some View {
        PLTCard {
            PLTStepperRow("Alerte après", valueText: monthsNeeded == 1 ? "1 mois" : "\(monthsNeeded) mois de suite", value: $monthsNeeded, in: 1...6)
            PLTStepperRow("À partir de", valueText: "\(thresholdHours) h d'écart par mois", value: $thresholdHours, in: 0...20)
        }
    }

    private func signed(_ minutes: Int) -> String {
        return (minutes > 0 ? "+" : (minutes < 0 ? "-" : "")) + Formatting.duration(minutes: abs(minutes))
    }

    private func note(_ minutes: Int) -> String {
        guard let rate = ctx.job.rate(on: ctx.now, calendar: ctx.calendar), minutes != 0 else {
            return "Sur les mois saisis."
        }
        let cents: Int = PayMath.roundedCents(Decimal(abs(minutes)) * rate / 60)
        return "Environ " + money.text(cents) + " brut, " + (minutes > 0 ? "peut-être pas payés." : "peut-être payés en trop.")
    }

    @ViewBuilder
    private func warning(_ list: [ArgentReconciliationRow]) -> some View {
        let sign: Int = ArgentReconciliation.persistentSign(list, months: monthsNeeded, thresholdMinutes: thresholdHours * 60)
        if sign != 0 {
            PLTBanner(kind: .warning, title: sign > 0 ? "Écart qui dure : heures peut-être non payées" : "Écart qui dure : trop-perçu possible",
                      message: "À vérifier avec ton employeur.")
        }
    }

    private var entry: some View {
        let month: Date = ArgentPeriod.closingMonth(of: interval(offset), calendar: ctx.calendar)
        let done: Int = ctx.pay(interval(offset), slips: data).seconds / 60
        return CTAddForm("Saisir une fiche", isOpen: $isTyping) {
            PLTStepperRow("Mois", valueText: ArgentPeriod.monthTitle(month, calendar: ctx.calendar), value: $offset, in: -6 ... -1)
            ArgentField(label: "Heures payées", text: $paidText,
                        placeholder: data.slips[key(month)]?.paidMinutes.map { ArgentFormat.decimalHours(minutes: $0) }
                            ?? (done > 0 ? "≈ " + ArgentFormat.decimalHours(minutes: done) : nil))
            Button("Enregistrer les heures") { savePaid(month) }
                .buttonStyle(.pltPrimary)
                .disabled(ArgentParse.minutes(paidText) == nil)
        }
    }

    private func savePaid(_ month: Date) {
        guard let minutes = ArgentParse.minutes(paidText) else { return }
        var slip: ArgentPayslip = data.slips[key(month)] ?? ArgentPayslip()
        slip.paidMinutes = minutes
        data.slips[key(month)] = slip
        paidText = ""
        isTyping = false
        let store: JSONFileStore<ArgentPayslipData> = ArgentStore.file("payslip_check")
        store.save(data)
    }

    @ViewBuilder
    private func dossier(_ list: [ArgentReconciliationRow]) -> some View {
        let known: [ArgentReconciliationRow] = list.filter { $0.gapMinutes != nil }
        if !known.isEmpty {
            ShareLink("Partager le tableau et un message", item: dossierText(known))
                .buttonStyle(.pltText)
        }
    }

    private func dossierText(_ list: [ArgentReconciliationRow]) -> String {
        var text: String = "Bonjour,\n\nJe compare mes heures avec mes fiches de paie et j'aimerais comprendre ces écarts :\n"
        for r in list {
            let due: String = r.dueMinutes == r.doneMinutes ? "" : "dû \(Formatting.duration(minutes: r.dueMinutes)), "
            text += "- \(r.title) : fait \(Formatting.duration(minutes: r.doneMinutes)), \(due)payé "
                + "\(Formatting.duration(minutes: r.paidMinutes ?? 0)), écart \(signed(r.gapMinutes ?? 0))\n"
        }
        return text + "\nÉcart cumulé : \(signed(ArgentReconciliation.totalGapMinutes(list))). Il y a peut-être une règle que je ne connais pas.\nMerci d'avance."
    }
}
