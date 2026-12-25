import SwiftUI
import SwiftData

struct BLReplayView: View {
    @Query(sort: \DetectionEvent.date) private var events: [DetectionEvent]
    @Query(sort: \WorkSession.startDate) private var sessions: [WorkSession]
    @State private var day: Date = Date()
    @State private var cursor: Double = 24
    @State private var playing: Bool = false
    @State private var hasOpened: Bool = false

    /// Le jour affiché là d'où on vient, nil depuis Outils.
    private let opened: Date?

    init(day: Date? = nil) { opened = day }

    private struct Line: Identifiable {
        let id: String
        let date: Date
        let text: String
        let detail: String
        let session: WorkSession?
    }

    var body: some View {
        FonctionPage(title: "Rejouer ma journée", hero: {
            ReponseHero(label: DonneesText.capitalized(Formatting.dayTitle(day, calendar: calendar)), value: Formatting.clock(hour: cursor))
            ribbon
            controls
        }, content: {
            PLTCard {
                DatePicker("Jour", selection: $day, in: ...Date(), displayedComponents: .date)
                    .frame(minHeight: 44)
            }
            timeline
        })
        .task(id: playing) { await play() }
        .onAppear {
            if hasOpened { return }
            hasOpened = true
            day = opened ?? ReplayRules.openingDay(sessions: sessions.map { (start: $0.startDate, end: $0.endDate) }, now: Date(), calendar: calendar)
            cursor = lastHour
        }
        // Le sélecteur réécrit l'heure du même jour : la lecture ne s'arrête que si la date change.
        .onChange(of: calendar.startOfDay(for: day)) { _, _ in
            playing = false
            cursor = lastHour
        }
    }

    private var calendar: Calendar { return Calendar.current }

    /// Maintenant pour aujourd'hui, minuit pour un jour passé.
    private var lastHour: Double {
        return calendar.isDateInToday(day) ? hour(Date()) : 24
    }

    private var ribbon: some View {
        let inputs: [DayTimelineInput] = sessions.map { (s: WorkSession) -> DayTimelineInput in
            return DayTimelineInput(start: s.startDate, end: s.endDate, activity: s.activity, isDoubt: !s.isConfirmed)
        }
        let segments: [DaySegment] = DayTimeline.segments(day: day, inputs: inputs, now: Date(), calendar: calendar)
        return HourRibbon(segments: segments, range: HourRange(from: 0, to: 24), nowHour: cursor,
                          summary: DayTimeline.summary(segments: segments))
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Slider(value: $cursor, in: 0...24)
                .pltKeepsSwipe()
                .accessibilityLabel("Curseur de lecture")
                .accessibilityValue(Formatting.clock(hour: cursor))
            HStack(spacing: Theme.Spacing.s) {
                Button(playing ? "Pause" : "Lecture") {
                    if !playing && cursor >= lastHour { cursor = 0 }
                    playing.toggle()
                }
                .buttonStyle(.pltSecondary)
                Button("Suivant") { stepForward() }
                    .buttonStyle(.pltSecondary)
                    .accessibilityLabel("Événement suivant")
            }
            .disabled(lines.isEmpty)
        }
    }

    private func play() async {
        while playing && cursor < lastHour {
            try? await Task.sleep(nanoseconds: 100_000_000)
            if Task.isCancelled { return }
            cursor = min(lastHour, cursor + 0.25)
        }
        playing = false
    }

    private func hour(_ date: Date) -> Double {
        let c: DateComponents = calendar.dateComponents([.hour, .minute], from: date)
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
    }

    private func stepForward() {
        cursor = ReplayRules.next(after: cursor, events: lines.map { hour($0.date) }, lastHour: lastHour)
    }

    private var lines: [Line] {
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
        for s in sessions {
            let name: String = s.place?.name ?? s.activity.title
            let source: String = s.source == .manual ? "Saisie à la main" : "Détection"
            if calendar.isDate(s.startDate, inSameDayAs: day) {
                let kept: String = s.chosenStart.map { ", retenu \(Formatting.clock($0, calendar: calendar))" } ?? ""
                result.append(Line(id: "a-\(s.uid.uuidString)", date: s.startDate, text: "Début : \(name)", detail: source + absorb([.arrivalConfirmed, .sessionStarted], at: s.startDate) + kept, session: s))
            }
            if let end = s.endDate, calendar.isDate(end, inSameDayAs: day) {
                let kept: String = s.chosenEnd.map { ", retenu \(Formatting.clock($0, calendar: calendar))" } ?? ""
                result.append(Line(id: "d-\(s.uid.uuidString)", date: end, text: "Fin : \(name)", detail: source + absorb([.departureConfirmed, .sessionStopped], at: end) + kept, session: s))
            }
        }
        // L'autorisation déjà bonne et la liste des lieux surveillés ne racontent rien de la journée.
        for e in today where !told.contains(e.uid) && e.kind != .monitoringStarted && e.detail != DiagnosticRules.alwaysGranted {
            let margin: String = e.accuracyMeters.map { "à \(Int($0)) m près" } ?? ""
            let joined: String = [e.detail, margin].filter { !$0.isEmpty }.joined(separator: ", ")
            let kind: DetectionEventKind = DetectionEventKind(rawValue: e.kindRaw) ?? .monitoringFailed
            result.append(Line(id: e.uid.uuidString, date: e.date, text: title(kind, place: e.placeName), detail: joined, session: nil))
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
        }
    }

    @ViewBuilder
    private var timeline: some View {
        let all: [Line] = lines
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
        if let session = line.session {
            NavigationLink {
                SessionDetailView(session: session)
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
               value: Formatting.clock(line.date, calendar: calendar), showsChevron: line.session != nil, showsSeparator: !isLast)
    }
}
