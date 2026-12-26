import SwiftUI

// Module job_duel : ton job et une offre face à face. Chaque réglage fait bouger les barres.

struct JobDuelView: View {
    var body: some View {
        ArgentScreen(title: "Deux jobs, lequel ?", needsRate: false) { (ctx: ArgentContext) in
            JobDuelBody(ctx: ctx)
        }
    }
}

private struct JobDuelBody: View {
    @Environment(AppSettings.self) private var settings
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @AppStorage(PayPreferences.Key.hideAmounts) private var hidden: Bool = false
    let ctx: ArgentContext

    @State private var data: JobDuelData = JobDuelData.load()
    /// Faux : ton job. Vrai : l'offre.
    @State private var editsOffer: Bool = true
    /// Remis à zéro : les champs repartent des valeurs connues.
    @State private var version: Int = 0

    private var smicCents: Int {
        return SmicReference.hourlyGross(on: ctx.now, calendar: ctx.calendar).map { PayMath.roundedCents($0) } ?? SmicReference.hourlyGrossCents
    }

    private var knownMine: JobOffer {
        let travel: ArgentTravelData = ArgentTravelData.load()
        let days: Int? = JobDuel.usualDays(sessions: ctx.facts.sessions, now: ctx.now, calendar: ctx.calendar)
        let trip: Int? = travel.oneWayMinutes > 0 ? travel.oneWayMinutes : ArgentTravel.estimate(facts: ctx.facts, mode: travel.mode)?.minutes
        // Un mois de quatre semaines, ramené à une.
        let cost: Int? = days.flatMap { ArgentTravel.monthlyCents(travel, days: $0 * 4) }.map { $0 / 4 }
        return JobDuel.known(employer: ctx.job.employerName, rateCents: ctx.job.rate(on: ctx.now, calendar: ctx.calendar).map { PayMath.roundedCents($0) },
                             weeklyHours: ctx.job.contract?.weeklyHours ?? 0, usualDays: days, tripMinutes: trip, weeklyCostCents: cost, smicCents: smicCents)
    }

    var body: some View {
        let applications: [JobHuntData.Application] = JobHuntData.load().applications
        let knownMine: JobOffer = self.knownMine
        let mine: JobOffer = data.mine.filled(by: knownMine)
        let knownOffer: JobOffer = JobDuel.knownOffer(mine: mine, applications: applications, smicCents: smicCents)
        let offer: JobOffer = data.offer.filled(by: knownOffer)
        let ratio: Double = NSDecimalNumber(decimal: ctx.config.netRatio).doubleValue
        let left: JobDuel.Score = JobDuel.score(mine, netRatio: ratio)
        let right: JobDuel.Score = JobDuel.score(offer, netRatio: ratio)
        let isUnder: Bool = JobDuel.isUnderMinimum(editsOffer ? data.offer : data.mine, on: ctx.now, calendar: ctx.calendar)
        FonctionPage(title: "Deux jobs, lequel ?", hero: {
            if JobDuel.isBlank(data.offer) {
                ToolHeadline("L'offre paie combien ?")
            } else {
                ReponseHero(label: offer.name ?? "", value: gapText(right.monthCents - left.monthCents), note: JobDuel.timeText(mine: left, offer: right))
            }
        }, content: {
            PLTCard {
                JobDuelBars(names: (mine.name ?? "", offer.name ?? ""), rounds: JobDuel.rounds(mine: left, offer: right), money: { money($0) })
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Picker("Job", selection: $editsOffer) {
                    Text(mine.name ?? "").tag(false)
                    Text(offer.name ?? "").tag(true)
                }
                .pickerStyle(.segmented)
                JobDuelForm(offer: editsOffer ? $data.offer : $data.mine, known: editsOffer ? knownOffer : knownMine,
                            names: editsOffer ? JobDuel.names(applications) : [])
                    .id("\(editsOffer)-\(version)")
            }
            if isUnder { minimum }
            if data != JobDuelData() {
                Button("Tout remettre à zéro") { reset() }
                    .buttonStyle(.pltText)
            }
            ArgentNote("Estimation au net, sans les majorations.")
        })
        .onChange(of: data) { (_: JobDuelData, value: JobDuelData) in value.save() }
    }

    private var minimum: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            PLTBanner(kind: .warning, title: "Sous le SMIC : \(settings.formatMoney(PayMath.units(fromCents: smicCents))) brut",
                      message: "Sauf avant 18 ans ou en apprentissage. À vérifier.")
            if let url = URL(string: SmicReference.sourceURL) {
                Link("Source : \(SmicReference.sourceName)", destination: url).buttonStyle(.pltText)
            }
        }
    }

    private func money(_ cents: Int) -> String {
        if hidden { return "••••" }
        // Au mois, les centimes ne veulent rien dire.
        return abs(cents) >= 10_000 ? settings.roughMoney(PayMath.units(fromCents: cents)) : settings.formatMoney(PayMath.units(fromCents: cents))
    }

    /// Moins de cinq euros d'écart sur un mois estimé : autant dire rien.
    private func gapText(_ cents: Int) -> String {
        if hidden { return "••••" }
        if abs(cents) <= JobDuel.sameMonth { return "Pareil par mois" }
        return "\(cents > 0 ? "+" : "−")\(settings.roughMoney(PayMath.units(fromCents: abs(cents)))) par mois"
    }

    private func reset() {
        let old: JobDuelData = data
        withAnimation(.snappy) { data = JobDuelData() }
        version += 1
        undoCenter?.register(message: "Remis à zéro") {
            $data.undo { $0 = old }
            version += 1
        }
    }
}

/// Les réglages d'un des deux jobs. En gris, ce que l'app sait déjà.
private struct JobDuelForm: View {
    @Binding var offer: JobOffer
    let known: JobOffer
    let names: [String]

    @State private var rate: String
    @State private var cost: String

    init(offer: Binding<JobOffer>, known: JobOffer, names: [String]) {
        self._offer = offer
        self.known = known
        self.names = names
        _rate = State(initialValue: ArgentParse.text(cents: offer.wrappedValue.rateCents))
        _cost = State(initialValue: ArgentParse.text(cents: offer.wrappedValue.weeklyCostCents))
    }

    var body: some View {
        let shown: JobOffer = offer.filled(by: known)
        PLTCard {
            PLTTextField(known.name ?? "", text: Binding<String>(get: { offer.name ?? "" }, set: { offer.name = $0.isEmpty ? nil : $0 }))
                .textFieldStyle(.plt)
                .accessibilityLabel("Nom du job")
            if names.count > 1 {
                DOFlowLayout {
                    ForEach(names.prefix(4), id: \.self) { (name: String) in
                        DOPill(title: name, isOn: shown.name == name) { offer.name = name }
                    }
                }
            }
            ArgentField(label: "Taux horaire brut", text: $rate, placeholder: ArgentParse.text(cents: known.rateCents))
            stepper("Heures par semaine", Formatting.duration(minutes: shown.weeklyMinutes ?? 0), \.weeklyMinutes, shown, 60...2880, step: 30)
            stepper("Jours par semaine", "\(shown.days ?? 0)", \.days, shown, 1...7)
            stepper("Trajet, aller", Formatting.duration(minutes: shown.tripMinutes ?? 0), \.tripMinutes, shown, 0...180, step: 5)
            ArgentField(label: "Frais par semaine", text: $cost, placeholder: ArgentParse.text(cents: known.weeklyCostCents))
        }
        .onChange(of: rate) { (_: String, text: String) in offer.rateCents = ArgentParse.cents(text).flatMap { $0 > 0 ? $0 : nil } }
        .onChange(of: cost) { (_: String, text: String) in offer.weeklyCostCents = ArgentParse.cents(text) }
    }

    private func stepper(_ title: String, _ text: String, _ path: WritableKeyPath<JobOffer, Int?>, _ shown: JobOffer, _ range: ClosedRange<Int>, step: Int = 1) -> some View {
        return PLTStepperRow(title, valueText: text, value: Binding<Int>(get: { shown[keyPath: path] ?? range.lowerBound }, set: { offer[keyPath: path] = $0 }),
                             in: range, step: step, isKnown: offer[keyPath: path] == nil)
    }
}

/// Les barres partent du milieu, chacune de son côté. Celle qui gagne garde sa couleur.
struct JobDuelBars: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let names: (mine: String, offer: String)
    let rounds: [JobDuel.Round]
    let money: (Int) -> String

    var body: some View {
        VStack(spacing: Theme.Spacing.m) {
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                Text(names.mine).foregroundStyle(palette.work).frame(maxWidth: .infinity, alignment: .leading)
                Text(names.offer).foregroundStyle(palette.study).multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.headline)
            .lineLimit(2)
            ForEach(rounds) { (round: JobDuel.Round) in line(round) }
        }
    }

    private func line(_ round: JobDuel.Round) -> some View {
        VStack(spacing: Theme.Spacing.xs) {
            if typeSize.isAccessibilitySize { title(round) }
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                value(round, round.mine, wins: round.winner < 0)
                Spacer(minLength: Theme.Spacing.xs)
                if !typeSize.isAccessibilitySize { title(round) }
                Spacer(minLength: Theme.Spacing.xs)
                value(round, round.offer, wins: round.winner > 0)
            }
            PLTGrow { (growth: Double) in
                HStack(spacing: 4) {
                    bar(round.share(round.mine) * growth, color: palette.work, isDim: round.winner > 0, edge: .trailing)
                    bar(round.share(round.offer) * growth, color: palette.study, isDim: round.winner < 0, edge: .leading)
                }
            }
            .frame(height: 14)
            .accessibilityHidden(true)
        }
        .pltAnimation(.spring(duration: 0.45, bounce: 0.2), value: round)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(JobDuelBars.name(round.kind)) : \(names.mine) \(text(round, round.mine)), \(names.offer) \(text(round, round.offer))")
    }

    private func title(_ round: JobDuel.Round) -> some View {
        Text(JobDuelBars.name(round.kind)).font(.footnote).foregroundStyle(palette.textSecondary)
    }

    private func value(_ round: JobDuel.Round, _ amount: Int, wins: Bool) -> some View {
        HStack(spacing: 4) {
            Text(text(round, amount))
                .font(.subheadline.weight(wins ? .bold : .regular).monospacedDigit())
                .contentTransition(.numericText())
            if wins { Image(systemName: "checkmark.circle.fill").font(.footnote).foregroundStyle(palette.success).transition(.scale.combined(with: .opacity)) }
        }
        .foregroundStyle(palette.textPrimary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func text(_ round: JobDuel.Round, _ amount: Int) -> String {
        return round.kind == .time ? Formatting.duration(minutes: amount).replacingOccurrences(of: " ", with: "\u{00A0}") : money(amount)
    }

    static func name(_ kind: JobDuel.Kind) -> String {
        switch kind {
        case .month: return "Net par mois"
        case .hour: return "Ton heure, trajet compris"
        case .time: return "Temps par semaine"
        }
    }

    private func bar(_ share: Double, color: Color, isDim: Bool, edge: HorizontalAlignment) -> some View {
        GeometryReader { (proxy: GeometryProxy) in
            Capsule().fill(color.opacity(isDim ? 0.35 : 1))
                .frame(width: max(4, proxy.size.width * share))
                .frame(maxWidth: .infinity, alignment: edge == .trailing ? .trailing : .leading)
        }
    }
}
