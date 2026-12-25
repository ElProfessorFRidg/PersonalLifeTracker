import SwiftUI

// Modules travel_cost, true_hourly_rate et tax_threshold.

struct ArgentTravelView: View {
    var body: some View {
        ArgentScreen(title: "Coût du trajet", needsRate: false) { (ctx: ArgentContext) in
            ArgentTravelBody(ctx: ctx)
        }
    }
}

private struct ArgentTravelBody: View {
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    let ctx: ArgentContext
    @State private var data: ArgentTravelData = ArgentTravelData.load()
    @State private var kmText: String = ""
    @State private var priceText: String = ""
    @State private var passText: String = ""
    @State private var refundText: String = ""
    @State private var minutesText: String = ""
    @State private var isElectric: Bool = false

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }

    private var known: (km: Int, minutes: Int)? {
        return ArgentTravel.estimate(facts: ctx.facts, mode: data.mode)
    }

    var body: some View {
        let month: DateInterval = FactPeriods.month(ctx.now, calendar: ctx.calendar)
        let days: Int = ArgentTravel.workDays(ctx.job.sessions, in: month, calendar: ctx.calendar)
        // Le chiffre suit ce que tu tapes, avant même d'enregistrer.
        let trip: ArgentTravelData = typed
        let cost: Int? = ArgentTravel.monthlyCents(trip, days: days)
        FonctionPage(title: "Coût du trajet", hero: {
            TripRoad(mode: trip.mode, km: trip.oneWayKm, minutes: trip.oneWayMinutes)
            ReponseHero(label: "Trajets ce mois-ci", value: cost.map { money.text($0) } ?? "À remplir",
                        note: cost.flatMap { netNote(cost: $0, month: month) } ?? savedNote(trip, days: days) ?? DonneesText.plural(days, "jour travaillé", "jours travaillés"))
            Picker("Mode", selection: $data.mode) {
                ForEach(ArgentTravelMode.allCases, id: \.self) { (m: ArgentTravelMode) in
                    Text(m.title).tag(m)
                }
            }
            .pickerStyle(.segmented)
        }, content: {
            AddHomeButton(places: ctx.facts.places)
            refundCard(trip)
            form
        })
    }

    /// La loi, pas une faveur : beaucoup ne la demandent jamais.
    @ViewBuilder
    private func refundCard(_ trip: ArgentTravelData) -> some View {
        let hours: Double = ctx.job.contract?.weeklyHours ?? 0
        let missing: Int = TransitRefund.missingCents(trip, weeklyHours: hours)
        if missing > 0 {
            PLTCard {
                Text(trip.refundCents > 0 ? "Il manque chaque mois" : "Ton employeur te doit chaque mois").font(.headline)
                Text(money.text(missing))
                    .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                    .contentTransition(.numericText(value: Double(missing)))
                    .pltAnimation(.snappy, value: missing)
                CTNote(text: TransitRefund.isReduced(hours)
                       ? "Estimation, au prorata de tes \(Formatting.duration(minutes: Int((hours * 60).rounded()))) par semaine. À vérifier"
                       : "Estimation, la moitié de l'abonnement. À vérifier")
                NavigationLink {
                    WorkMessageView(kind: .transport, travel: trip)
                } label: {
                    Label("Le demander", systemImage: "paperplane.fill")
                }
                .buttonStyle(.pltPrimary)
                Button("Je le touche déjà") {
                    refundText = ArgentParse.text(cents: trip.refundCents + missing)
                    save()
                }
                .buttonStyle(.pltText)
                CTSourceLink(source: TransitRefund.source)
            }
        }
    }

    private func netNote(cost: Int, month: DateInterval) -> String? {
        guard cost > 0, modules.isActive("pay"), ctx.job.hasRate else { return nil }
        let net: Int = ctx.pay(month).netCents
        guard net > 0 else { return nil }
        return "Net après trajet : " + money.text(net - cost) + ", soit \(cost * 100 / net) % de moins."
    }

    private func savedNote(_ trip: ArgentTravelData, days: Int) -> String? {
        guard let saved = ArgentTravel.savedCents(trip, days: days) else { return nil }
        return "≈\u{00A0}\(money.text(saved)) de moins qu'en voiture"
    }

    private var minutesField: some View {
        ArgentField(label: minutesText.isEmpty && known != nil ? "Durée aller en minutes (estimation)" : "Durée aller en minutes",
                    text: $minutesText, keyboard: .numberPad, placeholder: known.map { "\($0.minutes)" })
    }

    @ViewBuilder
    private var fields: some View {
        ArgentField(label: kmText.isEmpty && known != nil ? "Distance aller en km (estimation)" : "Distance aller en km",
                    text: $kmText, placeholder: known.map { "\($0.km)" })
        minutesField
        if data.mode == .car {
            car
            ArgentField(label: "Coût au km", text: $priceText)
            HStack {
                Text("Barème \(String(ArgentMileage.year)), à vérifier").font(.footnote).foregroundStyle(palette.textSecondary)
                Spacer(minLength: Theme.Spacing.s)
                if let url = URL(string: ArgentMileage.sourceURL) {
                    Link("Source", destination: url).font(.footnote.weight(.semibold)).frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        if data.mode == .transit {
            ArgentField(label: "Abonnement par mois", text: $passText)
        }
    }

    /// Personne ne connaît son coût au km : la puissance de la voiture suffit.
    private var car: some View {
        let known: (power: Int, isElectric: Bool)? = ArgentParse.number(priceText, max: 10).flatMap { ArgentMileage.car(for: $0) }
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("Ta voiture").font(.subheadline).foregroundStyle(palette.textSecondary)
            DOFlowLayout {
                ForEach(ArgentMileage.powers, id: \.self) { (power: Int) in
                    DOPill(title: "\(power) CV", isOn: known?.power == power) { pick(power, isElectric: isElectric) }
                }
                DOPill(title: "Électrique", isOn: isElectric) {
                    isElectric.toggle()
                    if let power = known?.power { pick(power, isElectric: isElectric) }
                }
            }
        }
    }

    private func pick(_ power: Int, isElectric: Bool) {
        priceText = String(ArgentMileage.rate(power: power, isElectric: isElectric)).replacingOccurrences(of: ".", with: ",")
        save()
    }

    private var form: some View {
        PLTCard {
            fields
            // À pied, rien à rembourser. Un forfait vélo existe.
            if data.mode != .walk { ArgentField(label: "Remboursement employeur par mois", text: $refundText) }
            PLTSaveButton(isChanged: typed != data) { save() }
        }
        .onAppear { fill() }
        .onChange(of: data.mode) { _, _ in save() }
    }

    private func fill() {
        // Une estimation enregistrée telle quelle reste en grisé : elle suit le mode choisi.
        kmText = data.oneWayKm > 0 && data.oneWayKm != Double(known?.km ?? 0) ? String(data.oneWayKm).replacingOccurrences(of: ".", with: ",") : ""
        priceText = data.costPerKm > 0 ? String(data.costPerKm).replacingOccurrences(of: ".", with: ",") : ""
        isElectric = ArgentMileage.car(for: data.costPerKm)?.isElectric ?? false
        passText = data.passCents > 0 ? ArgentParse.text(cents: data.passCents) : ""
        refundText = data.refundCents > 0 ? ArgentParse.text(cents: data.refundCents) : ""
        minutesText = data.oneWayMinutes > 0 && data.oneWayMinutes != known?.minutes ? "\(data.oneWayMinutes)" : ""
    }

    /// Ce que donnent les champs tels qu'ils sont remplis.
    private var typed: ArgentTravelData {
        var next: ArgentTravelData = data
        // Champ laissé vide : l'estimation affichée en grisé.
        next.oneWayKm = ArgentParse.number(kmText, max: 2000) ?? (kmText.isEmpty ? Double(known?.km ?? 0) : 0)
        next.costPerKm = ArgentParse.number(priceText, max: 10) ?? 0
        next.passCents = ArgentParse.cents(passText) ?? 0
        next.refundCents = ArgentParse.cents(refundText) ?? 0
        next.oneWayMinutes = Int(ArgentParse.number(minutesText, max: 600) ?? (minutesText.isEmpty ? Double(known?.minutes ?? 0) : 0))
        return next
    }

    private func save() {
        data = typed
        let store: JSONFileStore<ArgentTravelData> = ArgentStore.file("travel_cost")
        store.save(data)
    }
}

struct ArgentTrueRateView: View {
    var body: some View {
        ArgentScreen(title: "Vrai taux horaire") { (ctx: ArgentContext) in
            ArgentTrueRateBody(ctx: ctx)
        }
    }
}

private struct ArgentTrueRateBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    @AppStorage("plt.true_hourly_rate.prep") private var prepMinutes: Int = 0
    let ctx: ArgentContext
    /// Nombre de mois civils regardés (0 = depuis le début).
    @State private var months: Int = 1

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }

    private var periods: [DateInterval] {
        var count: Int = months
        if count == 0 {
            let first: Date = ctx.job.sessions.map { $0.start }.min() ?? ctx.now
            let diff: DateComponents = ctx.calendar.dateComponents(
                [.month], from: ArgentPeriod.monthStart(first, calendar: ctx.calendar), to: ctx.now)
            count = min(60, (diff.month ?? 0) + 1)
        }
        return (0..<count).map { (i: Int) -> DateInterval in FactPeriods.month(ctx.now, calendar: ctx.calendar, offset: -i) }
    }

    /// Aucune durée saisie dans Coût du trajet, mais Maison et le Taf sont connus.
    private var isTripEstimated: Bool {
        return !(modules.isActive("travel_cost") && ArgentTravelData.load().oneWayMinutes > 0) && ArgentTravel.estimate(facts: ctx.facts, mode: .car) != nil
    }

    private var result: ArgentTrueRate? {
        let travel: ArgentTravelData = ArgentTravelData.load()
        let useTravel: Bool = modules.isActive("travel_cost")
        // Rien de saisi : le trajet estimé entre Maison et le Taf compte quand même.
        let oneWay: Int = useTravel && travel.oneWayMinutes > 0 ? travel.oneWayMinutes : (ArgentTravel.estimate(facts: ctx.facts, mode: travel.mode)?.minutes ?? 0)
        let expenses: [ArgentExpense] = modules.isActive("expenses")
            ? ArgentExpenses.besidesTravel(ArgentExpensesData.load().expenses, travelCents: useTravel ? ArgentTravel.monthlyCents(travel, days: 1) : nil) : []
        var total: ArgentEstimate = ArgentEstimate()
        var tips: Int = 0
        let given: [Tip] = modules.isActive("tips") ? TipsData.load().tips : []
        var cost: Int = 0
        var days: Int = 0
        var count: Int = 0
        for p in periods {
            let e: ArgentEstimate = ctx.estimate(p)
            if e.seconds == 0 { continue }
            total = total + e
            let d: Int = ArgentTravel.workDays(ctx.job.sessions, in: p, calendar: ctx.calendar)
            days += d
            count += ctx.job.sessions.filter { $0.isConfirmed && $0.start >= p.start && $0.start < p.end }.count
            cost += ArgentExpenses.ownCents(expenses, in: p)
            tips += Tips.total(given, in: p)
            if useTravel { cost += ArgentTravel.monthlyCents(travel, days: d) ?? 0 }
        }
        return ArgentTrueRate.compute(netCents: total.netCents + tips, costCents: cost, workSeconds: total.seconds - total.unratedSeconds,
                                      sessionCount: count, workDays: days,
                                      oneWayMinutes: oneWay, prepMinutes: prepMinutes)
    }

    var body: some View {
        let r: ArgentTrueRate? = result
        FonctionPage(title: "Vrai taux horaire", hero: {
            ReponseHero(label: "Net d'une heure, tout compris", value: r.map { money.about($0.trueRateCents) } ?? "Aucune heure confirmée",
                        // Rien à déduire : les deux chiffres sont les mêmes, un seul suffit.
                        note: r.flatMap { $0.contractRateCents == $0.trueRateCents ? nil : "Contre " + money.text($0.contractRateCents) + " par heure travaillée" })
            Picker("Période", selection: $months) {
                Text("Ce mois").tag(1)
                Text("3 mois").tag(3)
                Text("Tout").tag(0)
            }
            .pickerStyle(.segmented)
        }, content: {
            if let r = r, r.isBitten { BittenCoinView(rate: r, money: { (cents: Int) -> String in money.about(cents) }) }
            if let r = r { ticket(r) }
            AddHomeButton(places: ctx.facts.places)
        }, settings: {
            PLTCard {
                PLTStepperRow("Préparation ou attente par session", valueText: Formatting.duration(minutes: prepMinutes),
                              value: $prepMinutes, in: 0...120, step: 5)
            }
        })
    }

    private func ticket(_ r: ArgentTrueRate) -> some View {
        PLTTicket(resultLabel: "Par heure", result: money.about(r.trueRateCents)) {
            PLTTicketLine(label: modules.isActive("tips") && !TipsData.load().tips.isEmpty ? "Net et pourboires" : "Net estimé", value: money.about(r.netCents))
            if r.costCents != 0 {
                PLTTicketLine(label: "Frais et trajets", value: money.text(r.costCents))
            }
            PLTTicketLine(label: "Heures travaillées", value: ArgentFormat.hours(r.workSeconds))
            if r.extraSeconds >= 60 {
                PLTTicketLine(label: isTripEstimated ? "Trajet estimé et préparation" : "Trajet et préparation", value: ArgentFormat.hours(r.extraSeconds))
            }
        }
    }
}

struct ArgentTaxView: View {
    var body: some View {
        ArgentScreen(title: "Seuil fiscal") { (ctx: ArgentContext) in
            ArgentTaxBody(ctx: ctx)
        }
    }
}

private struct ArgentTaxBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    let ctx: ArgentContext
    @State private var data: ArgentTaxData = ArgentTaxData.load()
    @State private var otherText: String = ""
    @State private var thresholdText: String = ""

    private var money: ArgentMoney { return ArgentMoney(settings: settings, hidden: hidden) }
    private var year: Int { return ctx.calendar.component(.year, from: ctx.now) }

    var body: some View {
        let known: ArgentTaxThreshold? = ArgentTaxThreshold.known(year: year)
        let threshold: Int = data.thresholdCents[String(year)] ?? known?.cents ?? 0
        let offset: Int = modules.isActive("pay_date") ? (ArgentPayDateData.load().rules[ctx.job.employerKey]?.monthOffset ?? 0) : 0
        let totals: ArgentEstimate = ArgentTaxThreshold.yearTotals(
            year: year, job: ctx.job, config: ctx.config, base: ctx.base,
            closingDay: ctx.closingDay(periodActive: modules.isActive("pay_period")), monthOffset: offset,
            now: ctx.now, calendar: ctx.calendar)
        let other: Int = data.otherCents[String(year)] ?? 0
        let income: Int = totals.netCents + other
        let level: Int = ArgentTaxThreshold.level(incomeCents: income, thresholdCents: threshold)
        FonctionPage(title: "Seuil fiscal", hero: {
            ReponseHero(label: "Salaires \(year) estimés", value: money.about(income),
                        note: threshold > 0 ? "Seuil " + money.text(threshold) : "Seuil de l'année à saisir")
            if threshold > 0 {
                PLTGauge(done: Double(income), target: Double(threshold),
                         summary: money.about(income) + " sur un seuil de " + money.text(threshold))
            }
        }, content: {
            banner(level)
            if let quarters = PensionQuarters.of(grossCents: totals.grossCents + other, year: year), income > 0 {
                pension(quarters)
            }
            form
            sources(known)
        })
    }

    @ViewBuilder
    private func banner(_ level: Int) -> some View {
        if level == 3 {
            PLTBanner(kind: .warning, title: "Seuil dépassé",
                      message: "Seule la partie au-dessus serait à déclarer.")
        } else if level > 0 {
            PLTBanner(kind: .info, title: level == 2 ? "Tu es à plus de 95 % du seuil" : "Tu es à plus de 80 % du seuil")
        }
    }

    /// Ce que les salaires de l'année valident pour la retraite, même en job étudiant.
    private func pension(_ quarters: PensionQuarters) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTListGroup {
                PLTRow(symbol: "hourglass", title: "Trimestres de retraite",
                       subtitle: quarters.missingCents.map { "Encore " + money.about($0) + " brut pour le suivant" },
                       value: "\(quarters.validated) sur 4", showsSeparator: false)
            }
            if let url = URL(string: PensionQuarters.sourceURL) {
                Link("Un trimestre : " + money.text(quarters.quarterCents) + " brut" + (quarters.isProvisional ? " (à vérifier)" : ""), destination: url)
                    .buttonStyle(.pltText)
            }
        }
    }

    private var form: some View {
        PLTCard {
            ArgentField(label: "Salaires nets d'autres employeurs", text: $otherText)
            ArgentField(label: "Seuil", text: $thresholdText,
                        placeholder: ArgentTaxThreshold.known(year: year).map { ArgentParse.text(cents: $0.cents) })
            PLTSaveButton(isChanged: typed != data) {
                data = typed
                let store: JSONFileStore<ArgentTaxData> = ArgentStore.file("tax_threshold")
                store.save(data)
            }
        }
        .onAppear {
            otherText = ArgentParse.text(cents: data.otherCents[String(year)])
            thresholdText = ArgentParse.text(cents: data.thresholdCents[String(year)])
        }
    }

    private var typed: ArgentTaxData {
        var next: ArgentTaxData = data
        next.otherCents[String(year)] = ArgentParse.cents(otherText)
        next.thresholdCents[String(year)] = ArgentParse.cents(thresholdText)
        return next
    }

    private func sources(_ known: ArgentTaxThreshold?) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            ArgentNote("Indicatif, pas un conseil fiscal.")
            CTInfoButton(title: "Conditions", text: "Pour les étudiants de 25 ans au plus au 1er janvier (salaires gagnés pendant les études ou les vacances). Le plafond se compare au net imposable, un peu plus haut que le net versé : garde de la marge. L'apprentissage et les stages ont d'autres règles.")
            if let k = known {
                ArgentNote(k.note + " Relevé le 22 décembre 2026.")
            }
            if let url = URL(string: ArgentTaxThreshold.sourceURL) {
                Link("Vérifier sur impots.gouv.fr", destination: url)
                    .buttonStyle(.pltText)
            }
        }
    }
}
