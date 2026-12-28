import SwiftUI
import SwiftData

struct BLReplayView: View {
    @Environment(\.modelContext) private var context
    /// Ceux du jour affiché, relus quand il change et jamais pendant la lecture.
    @State private var events: [DetectionEvent] = []
    @State private var day: Date
    @State private var cursor: Double
    @State private var playing: Bool = false
    @State private var hasOpened: Bool = false

    /// Le jour affiché là d'où on vient, nil depuis Outils.
    private let opened: Date?

    init(day: Date? = nil) {
        opened = day
        let first: Date = day ?? Date()
        _day = State(initialValue: first)
        // Dès la première image à la bonne heure : la carte ne passe pas par la nuit.
        _cursor = State(initialValue: Calendar.current.isDateInToday(first) ? BLReplayView.hour(Date(), calendar: Calendar.current) : 24)
    }

    private struct Line: Identifiable {
        let id: String
        let date: Date
        let text: String
        let detail: String
        let sessionID: UUID?
    }

    var body: some View {
        FactsReader { (facts: AppFacts) in page(facts) }
    }

    private func page(_ facts: AppFacts) -> some View {
        let lines: [Line] = story(facts)
        let film: DayFilm? = DayFilm.make(day: day, sessions: facts.sessions(in: FactPeriods.day(day, calendar: calendar), now: Date()),
                                          places: facts.places, now: Date(), calendar: calendar)
        let starts: [Date] = facts.sessions.map { $0.start }
        return FonctionPage(title: "Rejouer ma journée", hero: {
            DOPeriodNav(title: DonneesText.capitalized(DonneesText.nearDay(day, calendar: calendar)), previousLabel: "Jour précédent", nextLabel: "Jour suivant",
                        canGoBack: neighbour(-1, starts: starts) != nil, canGoForward: neighbour(1, starts: starts) != nil) { (step: Int) in
                if let next = neighbour(step, starts: starts) { day = next }
            }
            clock(film)
            if let film = film {
                DayFilmView(film: film, hour: cursor)
                    .animation(.linear(duration: BLReplayView.tick), value: cursor)
            }
            ribbon(facts)
            controls(lines, film: film)
        }, content: {
            timeline(lines)
            PLTCard {
                DatePicker("Aller au", selection: $day, in: ...Date(), displayedComponents: .date)
                    .frame(minHeight: 44)
            }
        })
        // Un léger coup quand le point arrive quelque part.
        .sensoryFeedback(trigger: playing ? place(film) : nil) { (_: Int?, new: Int?) -> SensoryFeedback? in
            return new == nil ? nil : .impact(weight: .light)
        }
        .task(id: playing) { await play(film) }
        .task(id: calendar.startOfDay(for: day)) {
            let span: DateInterval = FactPeriods.day(day, calendar: calendar)
            let from: Date = span.start
            let to: Date = span.end
            events = (try? context.fetch(FetchDescriptor<DetectionEvent>(predicate: #Predicate<DetectionEvent> { $0.date >= from && $0.date < to },
                                                                         sortBy: [SortDescriptor(\.date)]))) ?? []
        }
        .onAppear {
            if hasOpened { return }
            hasOpened = true
            day = opened ?? ReplayRules.openingDay(sessions: facts.sessions.map { (start: $0.start, end: $0.end) }, now: Date(), calendar: calendar)
            cursor = lastHour
        }
        // Le sélecteur réécrit l'heure du même jour : la lecture ne s'arrête que si la date change.
        .onChange(of: calendar.startOfDay(for: day)) { _, _ in
            playing = false
            cursor = lastHour
        }
    }

    /// L'heure du film. Un jour fini et au repos dit son total : « 24:00 » n'apprend rien.
    @ViewBuilder
    private func clock(_ film: DayFilm?) -> some View {
        if playing || cursor < 24 {
            ReponseHero(label: film?.caption(at: cursor) ?? "Il est", value: Formatting.clock(hour: cursor))
        } else if let film = film {
            ReponseHero(label: "Journée finie", value: Formatting.duration(minutes: film.minutes))
        } else {
            ToolHeadline("Rien ce jour-là")
        }
    }

    private var calendar: Calendar { return Calendar.current }

    /// Durée d'un pas de lecture, en secondes.
    private static let tick: Double = 0.1

    private func neighbour(_ step: Int, starts: [Date]) -> Date? {
        return ReplayRules.neighbour(of: day, step: step, starts: starts, now: Date(), calendar: calendar)
    }

    private func place(_ film: DayFilm?) -> Int? {
        guard let film = film, case .at(let spot) = film.moment(at: cursor) else { return nil }
        return spot
    }

    /// Maintenant pour aujourd'hui, minuit pour un jour passé.
    private var lastHour: Double {
        return calendar.isDateInToday(day) ? hour(Date()) : 24
    }

    private func ribbon(_ facts: AppFacts) -> some View {
        let inputs: [DayTimelineInput] = facts.sessions(in: FactPeriods.day(day, calendar: calendar), now: Date()).map { (s: SessionFact) -> DayTimelineInput in
            return DayTimelineInput(start: s.start, end: s.end, activity: s.activity, isDoubt: !s.isConfirmed)
        }
        let segments: [DaySegment] = DayTimeline.segments(day: day, inputs: inputs, now: Date(), calendar: calendar)
        return HourRibbon(segments: segments, range: HourRange(from: 0, to: 24), nowHour: cursor,
                          summary: DayTimeline.summary(segments: segments))
    }

    private func controls(_ lines: [Line], film: DayFilm?) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Slider(value: $cursor, in: 0...24)
                .pltKeepsSwipe()
                .accessibilityLabel("Curseur de lecture")
                .accessibilityValue(Formatting.clock(hour: cursor))
            HStack(spacing: Theme.Spacing.s) {
                Button(playing ? "Pause" : "Lecture") {
                    if !playing && cursor >= lastHour { cursor = min(film?.opening ?? 0, lastHour) }
                    playing.toggle()
                }
                .buttonStyle(.pltSecondary)
                Button("Suivant") { stepForward(lines) }
                    .buttonStyle(.pltSecondary)
                    .accessibilityLabel("Événement suivant")
            }
            .disabled(lines.isEmpty)
        }
    }

    private func play(_ film: DayFilm?) async {
        while playing && cursor < lastHour {
            try? await Task.sleep(nanoseconds: UInt64(BLReplayView.tick * 1_000_000_000))
            if Task.isCancelled { return }
            cursor = min(lastHour, cursor + (film?.speed(at: cursor) ?? 2.5) * BLReplayView.tick)
        }
        playing = false
    }

    private func hour(_ date: Date) -> Double { return BLReplayView.hour(date, calendar: calendar) }

    private static func hour(_ date: Date, calendar: Calendar) -> Double {
        let c: DateComponents = calendar.dateComponents([.hour, .minute], from: date)
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
    }

    private func stepForward(_ lines: [Line]) {
        cursor = ReplayRules.next(after: cursor, events: lines.map { hour($0.date) }, lastHour: lastHour)
    }

    private func story(_ facts: AppFacts) -> [Line] {
        var result: [Line] = []
        let today: [DetectionEvent] = events.filter { calendar.isDate($0.date, inSameDayAs: day) }
        var told: Set<UUID> = []
        /// Arrivée confirmée et session démarrée à la même minute que le début : une seule ligne, avec la précision.
        func absorb(_ kinds: Set<DetectionEventKind>, at date: Date) -> String {
            var margin: Double? = nil
            for e in today where abs(e.date.timeIntervalSince(date)) < 90 && DetectionEventKind(rawValue: e.kindRaw).map({ kinds.contains($0) }) == true {
                told.insert(e.uid)
                margin = margin ?? e.accuracyMeters
            }
            return margin.map { ", à \(Int($0)) m près" } ?? ""
        }
        for s in facts.sessions(in: FactPeriods.day(day, calendar: calendar), now: Date()) {
            let name: String = s.placeName ?? s.activity.title
            let source: String = s.source == .manual ? "Saisie à la main" : "Détection"
            if calendar.isDate(s.start, inSameDayAs: day) {
                let kept: String = s.chosenStart.map { ", retenu \(Formatting.clock($0, calendar: calendar))" } ?? ""
                result.append(Line(id: "a-\(s.id.uuidString)", date: s.start, text: "Début : \(name)", detail: source + absorb([.arrivalConfirmed, .sessionStarted], at: s.start) + kept, sessionID: s.id))
            } else {
                // Une nuit au taf : la journée commence sur place.
                result.append(Line(id: "a-\(s.id.uuidString)", date: calendar.startOfDay(for: day), text: "Déjà là : \(name)",
                                   detail: "Depuis \(Formatting.clock(s.start, calendar: calendar)), \(DonneesText.nearDay(s.start, calendar: calendar))", sessionID: s.id))
            }
            if let end = s.end, calendar.isDate(end, inSameDayAs: day) {
                let kept: String = s.chosenEnd.map { ", retenu \(Formatting.clock($0, calendar: calendar))" } ?? ""
                result.append(Line(id: "d-\(s.id.uuidString)", date: end, text: "Fin : \(name)", detail: source + absorb([.departureConfirmed, .sessionStopped], at: end) + kept, sessionID: s.id))
            }
        }
        // L'autorisation déjà bonne et la liste des lieux surveillés ne racontent rien de la journée.
        for e in today where !told.contains(e.uid) && e.kind != .monitoringStarted && e.detail != DiagnosticRules.alwaysGranted {
            let margin: String = e.accuracyMeters.map { "à \(Int($0)) m près" } ?? ""
            let joined: String = [DataTrustRules.readable(e.detail), margin].filter { !$0.isEmpty }.joined(separator: ", ")
            let kind: DetectionEventKind = DetectionEventKind(rawValue: e.kindRaw) ?? .monitoringFailed
            result.append(Line(id: e.uid.uuidString, date: e.date, text: title(kind, place: e.placeName), detail: joined, sessionID: nil))
        }
        return result.sorted { $0.date < $1.date }
    }

    private func title(_ kind: DetectionEventKind, place: String?) -> String {
        let name: String = place.map { " (\($0))" } ?? ""
        switch kind {
        case .regionEntered: return "Entrée dans la zone" + name
        case .regionExited: return "Sortie de la zone" + name
        case .arrivalConfirmed: return "Arrivée confirmée" + name
        case .visitNoted: return "Visite notée" + name
        case .entryRejected: return "Entrée ignorée" + name
        case .departureConfirmed: return "Départ confirmé" + name
        case .sessionStarted: return "Session démarrée" + name
        case .sessionStopped: return "Session arrêtée" + name
        case .ignoredShortVisit: return "Passage trop court ignoré" + name
        case .monitoringStarted: return "Suivi démarré" + name
        case .monitoringFailed: return "Suivi en échec" + name
        case .authorizationChanged: return "Autorisation modifiée" + name
        case .notificationSent: return "Notification envoyée" + name
        case .userCorrected: return "Corrigé par toi" + name
        case .passedBy: return "Passage retiré" + name
        }
    }

    @ViewBuilder
    private func timeline(_ all: [Line]) -> some View {
        let shown: [Line] = all.filter { hour($0.date) <= cursor + 0.001 }
        if all.isEmpty {
            CTEmpty(symbol: "clock", title: "Rien d'enregistré ce jour-là")
            BLAddSessionButton()
        } else if !shown.isEmpty {
            PLTListGroup {
                ForEach(shown) { line in
                    entry(line, isLast: line.id == shown.last?.id)
                }
            }
        }
    }

    @ViewBuilder
    private func entry(_ line: Line, isLast: Bool) -> some View {
        if let id = line.sessionID {
            NavigationLink {
                SessionByID(id: id)
            } label: {
                row(line, isLast: isLast)
            }
            .buttonStyle(.pltTap)
        } else {
            row(line, isLast: isLast)
        }
    }

    private func row(_ line: Line, isLast: Bool) -> some View {
        PLTRow(title: line.text, subtitle: line.detail.isEmpty ? nil : line.detail,
               value: Formatting.clock(line.date, calendar: calendar), showsChevron: line.sessionID != nil, showsSeparator: !isLast)
    }
}
