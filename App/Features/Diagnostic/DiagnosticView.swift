import SwiftUI
import SwiftData

/// Filtre du journal de détection.
enum DiagnosticJournalFilter: String, CaseIterable, Identifiable {
    case all
    case arrivalsAndDepartures
    case errors

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .all: return "Tout"
        case .arrivalsAndDepartures: return "Passages"
        case .errors: return "Erreurs"
        }
    }

    func accepts(_ family: DiagEventFamily) -> Bool {
        switch self {
        case .all: return true
        case .arrivalsAndDepartures: return family == .arrivalsAndDepartures
        case .errors: return family == .errors
        }
    }
}

/// Événements d'une même journée, du plus récent au plus ancien.
struct DiagnosticDayGroup: Identifiable {
    let day: Date
    var events: [DetectionEvent]
    var id: Date { return day }
}

/// Fiabilité et diagnostic (section 52). Poussé depuis Réglages.
/// Prototypes : design/prototype/src/screens/97_diagnostic.html et 95_fiabilite.html.
struct DiagnosticView: View {
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var context
    @Environment(GeofenceService.self) private var geofence
    @Environment(ModuleStore.self) private var modules

    @Query(sort: \DetectionEvent.date, order: .reverse) private var events: [DetectionEvent]
    @Query private var places: [Place]

    @State private var capabilities: CapabilityService = CapabilityService()
    @State private var permissions: PermissionRequester = PermissionRequester()
    @State private var filter: DiagnosticJournalFilter = .all
    @State private var showPurgeConfirm: Bool = false
    @State private var restartMessage: String? = nil
    @State private var purgeError: String? = nil
    @State private var addsPlace: Bool = false

    private static let maxDisplayedEvents: Int = 300

    var body: some View {
        PLTHeroScreen(title: "Diagnostic de la détection", hero: {
            summaryHero
        }, content: {
            checksSection
            if modules.isActive("detection_help") {
                DepannageEntryRow()
            }
            journalSection
        })
        .onAppear { capabilities.refresh() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active { capabilities.refresh() }
        }
        .sheet(isPresented: $addsPlace, onDismiss: { restartMonitoring() }) {
            LieuAjoutView(initialType: .taf)
        }
        .confirmationDialog("Vider le journal ?", isPresented: $showPurgeConfirm, titleVisibility: .visible) {
            Button("Vider le journal", role: .destructive) { purgeJournal() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Tes lieux et tes sessions ne bougent pas.")
        }
    }

    // MARK: Données

    private var diagnosticInput: DiagInput {
        return DiagInput(location: locationState,
                         preciseLocation: capabilities.hasPreciseLocation,
                         notificationsAllowed: capabilities.notifications == .allowed || capabilities.notifications == .provisional,
                         backgroundRefreshAvailable: capabilities.backgroundRefresh == .available,
                         placeCount: places.count,
                         isMonitoring: geofence.isMonitoring,
                         monitoringError: geofence.lastError,
                         monitoredCount: geofence.monitoredPlaceUIDs.count,
                         lastEventDate: geofence.lastEventDate ?? events.first?.date,
                         now: Date(),
                         isPaused: VacationPauseStore().isPaused(now: Date()))
    }

    private var locationState: DiagLocationState {
        switch capabilities.location {
        case .always: return .always
        case .whenInUse: return .whenInUse
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        }
    }

    // MARK: Résumé

    /// Le verdict, puis la seule action qui corrige.
    @ViewBuilder
    private var summaryHero: some View {
        let summary: DiagSummary = DiagnosticRules.summary(diagnosticInput)
        let needsSettings: Bool = DiagnosticRules.checks(diagnosticInput).contains { (c: DiagCheck) -> Bool in
            return c.fix == .openSettings
        }
        ReponseHero(label: summary.isAllGood ? "Détection" : "Cause la plus probable",
                    value: summary.causeID.map { DonneesText.capitalized(DiagnosticRules.causeName($0)) } ?? summary.title,
                    note: summary.isAllGood ? nil : summary.message)
        if permissions.location == .notDetermined {
            fixButton("Autoriser la localisation") { askLocation() }
        } else if summary.causeID == .places {
            fixButton("Ajouter un lieu") { addsPlace = true }
        } else if summary.causeID == .notifications && capabilities.notifications == .notDetermined {
            fixButton("Autoriser les notifications") { repairNotifications() }
        } else if needsSettings {
            fixButton("Réglages de l'iPhone") { permissions.openSystemSettings() }
        }
        Button("Relancer la surveillance") { restartMonitoring() }
            .buttonStyle(PLTHeroButtonStyle(tone: .neutral))
        if let message = restartMessage { PLTHeroCaption(message) }
    }

    private func fixButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(PLTHeroButtonStyle(tone: .neutral, isPrimary: true))
    }

    private func askLocation() {
        Task { @MainActor in
            await permissions.requestLocationAccess()
            restartMonitoring()
        }
    }

    /// Réparation d'une ligne en défaut. Nil : rien à toucher (ligne saine).
    private func repair(for check: DiagCheck) -> (() -> Void)? {
        if check.status == .ok { return nil }
        switch check.id {
        case .location:
            return { permissions.location == .notDetermined ? askLocation() : permissions.openSystemSettings() }
        case .notifications:
            return { repairNotifications() }
        case .places:
            return { addsPlace = true }
        case .monitoring, .monitoredCount, .lastEvent:
            return { restartMonitoring() }
        case .precise, .backgroundRefresh:
            return check.fix == .openSettings ? { permissions.openSystemSettings() } : nil
        }
    }

    private func repairNotifications() {
        Task { @MainActor in
            _ = await NotificationGate.repair()
            capabilities.refresh()
        }
    }

    // MARK: Ce que j'ai vérifié

    private var checksSection: some View {
        let checks: [DiagCheck] = DiagnosticRules.checks(diagnosticInput)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Ce que j'ai vérifié")
            PLTListGroup {
                ForEach(Array(checks.enumerated()), id: \.element.id) { index, check in
                    checkRow(check, isLast: index == checks.count - 1)
                }
            }
        }
    }

    private func checkRow(_ check: DiagCheck, isLast: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            StatusRow(symbol: symbol(for: check),
                      title: check.title,
                      subtitle: check.status == .ok ? nil : check.detail,
                      statusSymbol: check.status == .ok ? "checkmark" : "exclamationmark.triangle.fill",
                      statusText: check.status.title,
                      level: statusLevel(check.status),
                      showsSeparator: false,
                      action: repair(for: check))
            .accessibilityLabel("\(check.title), \(check.status.title). \(check.detail)")
            if !isLast {
                Rectangle()
                    .fill(palette.separator)
                    .frame(height: 0.5)
                    .padding(.leading, Theme.Spacing.m)
            }
        }
    }

    private func statusLevel(_ status: DiagStatus) -> StatusLevel {
        switch status {
        case .ok: return .ok
        case .warning: return .warn
        case .blocking: return .error
        }
    }

    private func symbol(for check: DiagCheck) -> String {
        switch check.id {
        case .location: return "location.fill"
        case .precise: return "scope"
        case .notifications: return "bell.fill"
        case .backgroundRefresh: return "arrow.triangle.2.circlepath"
        case .places: return "mappin.and.ellipse"
        case .monitoring: return "dot.radiowaves.left.and.right"
        case .monitoredCount: return "number"
        case .lastEvent: return "clock"
        }
    }

    private func restartMonitoring() {
        geofence.refreshMonitoredPlaces()
        capabilities.refresh()
        restartMessage = "Surveillance relancée à \(Formatting.clock(Date(), calendar: Calendar.current))."
    }

    // MARK: Journal

    private var filteredEvents: [DetectionEvent] {
        var result: [DetectionEvent] = []
        let worth: [Bool] = DiagnosticRules.isWorthShowing(events.map { (e: DetectionEvent) -> (kind: String, detail: String) in
            return (kind: e.kindRaw, detail: e.detail)
        })
        for (index, event) in events.enumerated() where worth[index] {
            if filter.accepts(DiagnosticRules.family(forKind: event.kindRaw, detail: event.detail)) {
                result.append(event)
                if result.count >= DiagnosticView.maxDisplayedEvents { break }
            }
        }
        return result
    }

    private func groups(of list: [DetectionEvent]) -> [DiagnosticDayGroup] {
        let calendar: Calendar = Calendar.current
        var result: [DiagnosticDayGroup] = []
        for event in list {
            let day: Date = calendar.startOfDay(for: event.date)
            if let last = result.last, last.day == day {
                result[result.count - 1].events.append(event)
            } else {
                result.append(DiagnosticDayGroup(day: day, events: [event]))
            }
        }
        return result
    }

    private var journalSection: some View {
        let shown: [DetectionEvent] = filteredEvents
        let dayGroups: [DiagnosticDayGroup] = groups(of: shown)
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            PLTSectionHeader(title: "Journal de détection")
            Picker("Filtre du journal", selection: $filter) {
                ForEach(DiagnosticJournalFilter.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            if let message = purgeError {
                PLTBanner(kind: .error, title: "Ça n'a pas marché", message: message)
            }
            if shown.isEmpty {
                PLTEmptyState(symbol: "list.bullet.rectangle",
                              title: events.isEmpty ? "Le journal est vide" : "Rien dans ce filtre")
            } else {
                ForEach(dayGroups) { group in
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        Text(DonneesText.capitalized(DonneesText.nearDay(group.day, calendar: Calendar.current)))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.textSecondary)
                            .accessibilityAddTraits(.isHeader)
                        PLTListGroup {
                            ForEach(Array(group.events.enumerated()), id: \.element.uid) { index, event in
                                eventRow(event, isLast: index == group.events.count - 1)
                            }
                        }
                    }
                }
            }
            if !events.isEmpty {
                Button("Vider le journal", role: .destructive) { showPurgeConfirm = true }
                    .buttonStyle(.pltText)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func eventRow(_ event: DetectionEvent, isLast: Bool) -> some View {
        let family: DiagEventFamily = DiagnosticRules.family(forKind: event.kindRaw, detail: event.detail)
        // Le nom d'aujourd'hui, même si tu as renommé le lieu depuis.
        let place: Place? = places.first(where: { (p: Place) -> Bool in return p.uid == event.placeUID })
        let title: String = DiagnosticRules.sentence(forKind: event.kindRaw, placeName: place?.name ?? event.placeName, detail: event.detail)
        var parts: [String] = []
        let detail: String = DataTrustRules.readable(event.detail).trimmingCharacters(in: .whitespacesAndNewlines)
        // Le titre le dit déjà : pas deux fois.
        if !detail.isEmpty && !title.hasPrefix(detail) && detail != DiagnosticRules.alwaysGranted {
            // Le titre dit déjà « Lieux surveillés ».
            parts.append(detail.replacingOccurrences(of: " lieux surveillés", with: ""))
        }
        if let accuracy = DiagnosticRules.accuracyText(event.accuracyMeters) {
            parts.append("Précision \(accuracy)")
        }
        let subtitle: String? = parts.isEmpty ? nil : parts.joined(separator: " · ")
        return PLTRow(symbol: eventSymbol(event.kindRaw, family: family),
                      tone: eventTone(family),
                      title: title,
                      subtitle: subtitle,
                      value: Formatting.clock(event.date, calendar: Calendar.current),
                      showsSeparator: !isLast)
    }

    private func eventSymbol(_ kind: String, family: DiagEventFamily) -> String {
        if family == .errors { return "exclamationmark.triangle.fill" }
        switch DetectionEventKind(rawValue: kind) {
        case .regionEntered, .arrivalConfirmed: return "arrow.down.to.line"
        case .regionExited, .departureConfirmed: return "arrow.up.right"
        case .visitNoted: return "mappin"
        case .entryRejected, .ignoredShortVisit, .passedBy: return "xmark"
        case .sessionStarted: return "play.fill"
        case .sessionStopped: return "stop.fill"
        case .monitoringStarted: return "dot.radiowaves.left.and.right"
        case .authorizationChanged: return "location.fill"
        case .notificationSent: return "bell.fill"
        case .userCorrected: return "pencil"
        case .monitoringFailed, .none: return "exclamationmark.triangle.fill"
        }
    }

    private func eventTone(_ family: DiagEventFamily) -> PLTTone {
        switch family {
        case .arrivalsAndDepartures: return .accent
        case .errors: return .danger
        case .other: return .neutral
        }
    }

    private func purgeJournal() {
        do {
            try context.delete(model: DetectionEvent.self)
            try context.save()
            purgeError = nil
        } catch {
            purgeError = "Je n'ai pas réussi à vider le journal. Rien n'a été effacé."
        }
    }
}
