import SwiftUI
import SwiftData

/// Raisons d'un score, chacune ouvrant la première session concernée.
struct TrustReasonsList: View {
    let reasons: [TrustReason]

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
        if let target = reason.sessionIDs.first {
            NavigationLink {
                SessionByID(id: target)
            } label: {
                PLTRow(symbol: symbol, title: reason.text, showsChevron: true, showsSeparator: !isLast)
            }
            .buttonStyle(.pltRow)
        } else {
            PLTRow(symbol: symbol, tone: reason.isProblem ? .accent : .work, title: reason.text, showsSeparator: !isLast)
        }
    }
}

/// Écran `data_trust` : est-ce que je peux me fier à mes chiffres ?
struct DataTrustView: View {
    @Query(FetchDescriptor<DetectionEvent>.trust) private var events: [DetectionEvent]
    /// Nil : cette semaine, ou ce mois-ci tant que rien n'y est fini.
    @State private var chosen: Bool? = nil
    /// Les fichiers réparés récemment, dont l'original est gardé.
    @State private var damaged: [URL] = []

    var body: some View {
        FactsReader { facts in
            content(facts)
        }
        .task { damaged = JSONRepair.recentCopies(in: JSONFileStore<Int>.defaultDirectory(), now: Date()) }
    }

    private func report(_ facts: AppFacts, in interval: DateInterval) -> TrustReport? {
        return DataTrustRules.period(interval, facts: facts, now: Date(), calendar: Calendar.current)
    }

    private func content(_ facts: AppFacts) -> some View {
        let week: DateInterval = FactPeriods.week(Date(), calendar: Calendar.current)
        let month: DateInterval = FactPeriods.month(Date(), calendar: Calendar.current)
        let showsMonth: Bool = chosen ?? (self.report(facts, in: week) == nil && self.report(facts, in: month) != nil)
        let interval: DateInterval = showsMonth ? month : week
        let report: TrustReport? = self.report(facts, in: interval)
        return PLTHeroScreen(title: "Score de tes données") {
            Picker("Période", selection: Binding<Bool>(get: { showsMonth }, set: { chosen = $0 })) {
                Text("Cette semaine").tag(false)
                Text("Ce mois-ci").tag(true)
            }
            .pickerStyle(.segmented)
            if let report = report {
                gauge(report)
            } else {
                ToolHeadline("Aucune session terminée")
            }
        } content: {
            if !damaged.isEmpty {
                PLTBanner(kind: .warning, title: "\(DonneesText.plural(damaged.count, "fichier abîmé réparé", "fichiers abîmés réparés"))", message: "L'original est gardé dans l'app.")
            }
            if let report = report {
                if !report.reasons.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        PLTSectionHeader(title: "À régler")
                        TrustReasonsList(reasons: report.reasons)
                    }
                }
                daysSection(facts, in: interval)
            }
            placesSection(facts)
            DOMention(text: "Calcul du score", detail: DataTrustRules.scale)
        }
    }

    /// Sur 100, l'arc plein : tout est sûr.
    private func gauge(_ report: TrustReport) -> some View {
        PLTArcGauge(done: Double(report.score), target: 100, tone: .neutral, summary: "Score \(report.score) %, \(report.level.title)") {
            VStack(spacing: Theme.Spacing.xs) {
                PLTHeroFigure("\(report.score) %")
                ReliabilityBadge(report.level)
            }
        }
    }

    private struct DayScore: Identifiable {
        let day: Date
        let report: TrustReport
        var id: Date { return day }
    }

    private func daysSection(_ facts: AppFacts, in interval: DateInterval) -> some View {
        let calendar: Calendar = Calendar.current
        let days: [DayScore] = FactPeriods.days(in: interval, calendar: calendar).reversed().compactMap { (day: Date) -> DayScore? in
            let one: DateInterval = FactPeriods.day(day, calendar: calendar)
            return DataTrustRules.period(one, facts: facts, now: Date(), calendar: calendar).map { DayScore(day: day, report: $0) }
        }
        return VStack(alignment: .leading, spacing: 12) {
            PLTSectionHeader(title: "Jour par jour")
            PLTListGroup {
                ForEach(days) { (item: DayScore) in
                    PlanningJourLien(day: item.day, title: DonneesText.capitalized(DonneesText.nearDay(item.day, calendar: calendar)),
                                     subtitle: item.report.reasons.isEmpty ? item.report.level.title : item.report.reasons.map { $0.text }.joined(separator: ", "),
                                     value: "\(item.report.score) %", showsSeparator: item.id != days.last?.id)
                }
            }
        }
    }

    @ViewBuilder
    private func placesSection(_ facts: AppFacts) -> some View {
        if !facts.places.isEmpty {
            let trust: [TrustEvent] = events.map { $0.trustEvent }
            VStack(alignment: .leading, spacing: 12) {
                PLTSectionHeader(title: "Détection par lieu")
                PLTListGroup {
                    ForEach(facts.places) { (place: PlaceFact) in
                        placeRow(place, facts: facts, events: trust)
                    }
                }
            }
        }
    }

    private func placeRow(_ place: PlaceFact, facts: AppFacts, events: [TrustEvent]) -> some View {
        let report: TrustReport? = DataTrustRules.place(place.id, sessions: facts.sessions, events: events, now: Date())
        let isLast: Bool = place.id == facts.places.last?.id
        guard let report = report else {
            return PLTRow(title: place.name, subtitle: "Moins de \(DataTrustRules.placeMinimum) sessions depuis la première détection",
                          value: "Inconnu", showsSeparator: !isLast)
        }
        return PLTRow(title: place.name, subtitle: report.reasons.map { $0.text }.joined(separator: "\n"),
                      value: report.level.title, showsSeparator: !isLast)
    }
}

/// Badge d'un lieu, sur sa fiche : un toucher donne les raisons. Rien tant qu'il n'y a pas assez de recul.
struct PlaceReliabilityBadge: View {
    @Environment(\.palette) private var palette
    @Environment(ModuleStore.self) private var modules: ModuleStore?
    @Query private var events: [DetectionEvent]
    let place: Place

    init(place: Place) {
        self.place = place
        _events = Query(FetchDescriptor<DetectionEvent>.trust)
    }

    private var report: TrustReport? {
        guard modules?.isActive("data_trust") == true else { return nil }
        return DataTrustRules.place(place.uid, sessions: place.sessions.map { $0.trustFact },
                                    events: events.map { $0.trustEvent }, now: Date())
    }

    var body: some View {
        if let report = report {
            NavigationLink {
                DataTrustView()
            } label: {
                HStack(spacing: Theme.Spacing.s) {
                    Text("Détection")
                        .font(.subheadline)
                    ReliabilityBadge(report.level)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(palette.textSecondary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pltTap)
        }
    }
}

/// Badge d'une session, pour l'entête de son détail.
struct SessionReliabilityBadge: View {
    @Environment(ModuleStore.self) private var modules: ModuleStore?
    @Environment(AppSettings.self) private var settings
    let session: WorkSession
    let others: [SessionFact]

    private var report: TrustReport? {
        guard modules?.isActive("data_trust") == true, let end = session.endDate else { return nil }
        let now: Date = Date()
        let near: [SessionFact] = others.filter { $0.start < end && ($0.end ?? now) > session.startDate }
        return DataTrustRules.session(session.trustFact, others: near, base: settings.calculationBase, now: now, calendar: session.calendar)
    }

    var body: some View {
        if let report = report {
            ReliabilityBadge(report.level)
        }
    }
}

extension FetchDescriptor where T == DetectionEvent {
    /// Les seuls événements qui changent une note de fiabilité.
    static var trust: FetchDescriptor<DetectionEvent> {
        let corrected: String = DetectionEventKind.userCorrected.rawValue
        let refused: String = DetectionEventKind.entryRejected.rawValue
        let arrived: String = DetectionEventKind.arrivalConfirmed.rawValue
        return FetchDescriptor<DetectionEvent>(predicate: #Predicate<DetectionEvent> { e in
            e.kindRaw == corrected || e.kindRaw == refused || e.kindRaw == arrived
        })
    }
}
