import SwiftUI
import SwiftData

/// Raisons d'un score, chacune ouvrant la première session concernée.
struct TrustReasonsList: View {
    @Environment(\.palette) private var palette
    @Query private var sessions: [WorkSession]
    let reasons: [TrustReason]

    private func session(_ reason: TrustReason) -> WorkSession? {
        guard let first = reason.sessionIDs.first else { return nil }
        return sessions.first(where: { $0.uid == first })
    }

    var body: some View {
        PLTListGroup {
            ForEach(reasons) { (reason: TrustReason) in
                row(reason)
            }
        }
    }

    @ViewBuilder
    private func row(_ reason: TrustReason) -> some View {
        let isLast: Bool = reason.id == reasons.last?.id
        let symbol: String = reason.isProblem ? "exclamationmark.circle" : "checkmark.circle"
        if let target = session(reason) {
            NavigationLink {
                SessionDetailView(session: target)
            } label: {
                PLTRow(symbol: symbol, title: reason.text, subtitle: "Voir la session", showsChevron: true, showsSeparator: !isLast)
            }
            .buttonStyle(.plain)
        } else {
            PLTRow(symbol: symbol, tone: reason.isProblem ? .accent : .work, title: reason.text, showsSeparator: !isLast)
        }
    }
}

/// Écran `data_trust` : est-ce que je peux me fier à mes chiffres ?
struct DataTrustView: View {
    @Environment(\.palette) private var palette
    @Query private var events: [DetectionEvent]
    @State private var showsMonth: Bool = false

    var body: some View {
        PLTScreen(title: "Fiabilité") {
            Picker("Période", selection: $showsMonth) {
                Text("Cette semaine").tag(false)
                Text("Ce mois-ci").tag(true)
            }
            .pickerStyle(.segmented)
            FactsReader { facts in
                content(facts)
            }
        }
    }

    private var interval: DateInterval {
        let now: Date = Date()
        return showsMonth ? FactPeriods.month(now, calendar: Calendar.current) : FactPeriods.week(now, calendar: Calendar.current)
    }

    @ViewBuilder
    private func content(_ facts: AppFacts) -> some View {
        let report: TrustReport? = DataTrustRules.period(interval, facts: facts, now: Date(), calendar: Calendar.current)
        if let report = report {
            scoreCard(report)
            if !report.reasons.isEmpty {
                PLTSectionHeader(title: "À régler")
                TrustReasonsList(reasons: report.reasons)
            }
            daysSection(facts)
        } else {
            PLTEmptyState(symbol: "checkmark.shield", title: "Rien à mesurer pour l'instant",
                          message: "Dès que t'as une session terminée sur la période, je te dis si tu peux t'y fier.")
        }
        placesSection(facts)
        Text(DataTrustRules.scale)
            .font(.footnote)
            .foregroundStyle(palette.textSecondary)
    }

    private func scoreCard(_ report: TrustReport) -> some View {
        PLTCard {
            Text("\(report.score) %")
                .font(.largeTitle.weight(.bold).monospacedDigit())
                .foregroundStyle(palette.textPrimary)
            ReliabilityBadge(report.level)
            Text(report.reasons.isEmpty ? "Tout est confirmé, tu peux envoyer tes heures." : "Règle les points ci-dessous avant d'envoyer tes heures.")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private struct DayScore: Identifiable {
        let day: Date
        let report: TrustReport
        var id: Date { return day }
    }

    @ViewBuilder
    private func daysSection(_ facts: AppFacts) -> some View {
        let calendar: Calendar = Calendar.current
        let days: [DayScore] = FactPeriods.days(in: interval, calendar: calendar).reversed().compactMap { (day: Date) -> DayScore? in
            let one: DateInterval = FactPeriods.day(day, calendar: calendar)
            return DataTrustRules.period(one, facts: facts, now: Date(), calendar: calendar).map { DayScore(day: day, report: $0) }
        }
        PLTSectionHeader(title: "Jour par jour")
        PLTListGroup {
            ForEach(days) { (item: DayScore) in
                PLTRow(title: DonneesText.day(item.day, calendar: calendar),
                       subtitle: item.report.reasons.isEmpty ? item.report.level.title : item.report.reasons.map { $0.text }.joined(separator: ", "),
                       value: "\(item.report.score) %", showsSeparator: item.id != days.last?.id)
            }
        }
    }

    @ViewBuilder
    private func placesSection(_ facts: AppFacts) -> some View {
        if !facts.places.isEmpty {
            PLTSectionHeader(title: "Détection par lieu")
            let trust: [TrustEvent] = events.map { $0.trustEvent }
            ForEach(facts.places) { (place: PlaceFact) in
                placeCard(place, facts: facts, events: trust)
            }
        }
    }

    private func placeCard(_ place: PlaceFact, facts: AppFacts, events: [TrustEvent]) -> some View {
        let report: TrustReport? = DataTrustRules.place(place.id, sessions: facts.sessions, events: events, now: Date())
        return PLTCard {
            Text(place.name)
                .font(.body.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
            if let report = report {
                ReliabilityBadge(report.level)
                Text(report.reasons.map { $0.text }.joined(separator: ". ") + ".")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            } else {
                Text("Je ne sais pas encore : il me faut 3 sessions en 90 jours.")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Badge d'un lieu, pour la liste des lieux. Rien tant qu'il n'y a pas assez de recul.
struct PlaceReliabilityBadge: View {
    @Environment(ModuleStore.self) private var modules: ModuleStore?
    @Query private var events: [DetectionEvent]
    let place: Place

    init(place: Place) {
        self.place = place
        let corrected: String = DetectionEventKind.userCorrected.rawValue
        let refused: String = DetectionEventKind.entryRejected.rawValue
        let arrived: String = DetectionEventKind.arrivalConfirmed.rawValue
        _events = Query(filter: #Predicate<DetectionEvent> { e in
            e.kindRaw == corrected || e.kindRaw == refused || e.kindRaw == arrived
        })
    }

    private var report: TrustReport? {
        guard modules?.isActive("data_trust") == true else { return nil }
        return DataTrustRules.place(place.uid, sessions: place.sessions.map { $0.trustFact },
                                    events: events.map { $0.trustEvent }, now: Date())
    }

    var body: some View {
        if let report = report {
            ReliabilityBadge(report.level)
                .padding(.leading, 68)
                .padding(.bottom, Theme.Spacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Badge d'une session, pour l'entête de son détail.
struct SessionReliabilityBadge: View {
    @Environment(ModuleStore.self) private var modules: ModuleStore?
    @Environment(AppSettings.self) private var settings
    let session: WorkSession
    let others: [WorkSession]

    private var report: TrustReport? {
        guard modules?.isActive("data_trust") == true, let end = session.endDate else { return nil }
        let now: Date = Date()
        let near: [SessionFact] = others.filter { $0.startDate < end && ($0.endDate ?? now) > session.startDate }.map { $0.trustFact }
        return DataTrustRules.session(session.trustFact, others: near, base: settings.calculationBase, now: now, calendar: session.calendar)
    }

    var body: some View {
        if let report = report {
            ReliabilityBadge(report.level)
        }
    }
}
