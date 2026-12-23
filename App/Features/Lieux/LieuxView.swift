import SwiftUI
import SwiftData
import UIKit

/// Onglet Lieux : la carte commune, le lieu où tu es, ce qui est à vérifier, puis la liste.
struct LieuxView: View {
    @Environment(GeofenceService.self) private var geofence
    @Environment(ModuleStore.self) private var modules
    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \Place.name) private var places: [Place]
    @Query private var contracts: [Contract]
    /// Lu pour que l'écran suive le planning : c'est lui qui dit où est le taf.
    @Query private var shifts: [PlannedShift]
    @Query(filter: #Predicate<WorkSession> { $0.endDate == nil }, sort: \WorkSession.startDate, order: .reverse)
    private var openSessions: [WorkSession]
    @AppStorage("plt.discovery.automaticMapsLookup") private var automaticMapsLookup = false
    @State private var showsAdd = false
    @State private var showsMerge = false
    @State private var ignoredAuditIDs: Set<String> = PlaceAuditIgnore.load()
    @State private var configureCurrentWorkplace = false
    @State private var permissions = PermissionRequester()
    @State private var isRequestingLocation = false
    @State private var locationDenied = false
    @State private var selectedSuggestion: DiscoveredPlace?

    var body: some View {
        let discovery = geofence.discovery
        let discoveryActive = modules.isActive("place_discovery")
        let reading: PlaceReading = discovery.reading(places: places, contractPlaceUIDs: contractPlaceUIDs)
        let plan: PlaceSuggestionPlan = reading.plan
        let problems: [PlaceAuditProblem] = visibleProblems(reading)
        let suggestions: [DiscoveredPlace] = plan.suggestions.map { (i: PlaceSuggestionItem) -> DiscoveredPlace in return i.suggestion }
        let lookupIDs = automaticMapsLookup ? suggestions.map(\.id).sorted { $0.uuidString < $1.uuidString } : []

        PLTScreen(title: "Lieux", hidesNavigationBar: true) {
            PLTRootHeader(eyebrow: headerEyebrow, title: "Lieux") {
                PLTIconButton(systemName: "plus", label: "Ajouter un lieu") { addPlace(here: false) }
            }
            if locationDenied {
                PLTBanner(kind: .error,
                          title: "Localisation désactivée",
                          message: "Tes arrivées ne sont plus détectées.",
                          actionTitle: "Réglages de l'iPhone",
                          action: openSettings)
            }
            if !places.isEmpty {
                PlacesOverviewMap(items: places.map { PlaceMapItem($0) })
            }
            if let session = currentSession, let place = session.place {
                currentPlaceCard(place, session: session)
            }
            if !problems.isEmpty {
                auditCard(problems)
            }
            savedPlacesSection(reading.facts)
            if discoveryActive {
                discoverySection(suggestions, enlargements: plan.enlargements, decisions: reading.decisions)
            }
            settingsSection(discoveryActive: discoveryActive)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: suggestions.map(\.id))
        .sheet(isPresented: $showsAdd) {
            LieuAjoutView(locateOnOpen: configureCurrentWorkplace, initialType: configureCurrentWorkplace ? .taf : nil)
        }
        .sheet(isPresented: $showsMerge) {
            LieuFusionView()
        }
        .sheet(item: $selectedSuggestion) { candidate in
            DiscoveredPlaceCard(candidate: candidate, discovery: discovery, contractPlaceUIDs: contractPlaceUIDs)
        }
        .task(id: lookupIDs) {
            guard automaticMapsLookup else { return }
            let pendingLookups = suggestions.filter { $0.context == nil }.prefix(5)
            for candidate in pendingLookups {
                guard !Task.isCancelled else { return }
                await discovery.enrich(candidate)
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                locationDenied = LocationOnce.isDenied()
                discovery.refresh()
            }
        }
    }

    private func visibleProblems(_ reading: PlaceReading) -> [PlaceAuditProblem] {
        let found: [PlaceAuditProblem] = reading.problems + (shifts.isEmpty ? [] : geofence.discovery.unplannedProblems())
        return found.filter { (p: PlaceAuditProblem) -> Bool in return !ignoredAuditIDs.contains(p.id) }
    }

    /// La session en cours dans un lieu : le lieu où tu es.
    private var currentSession: WorkSession? {
        return openSessions.first { (s: WorkSession) -> Bool in return s.place != nil }
    }

    private func addPlace(here: Bool) {
        configureCurrentWorkplace = here
        showsAdd = true
    }

    private func currentPlaceCard(_ place: Place, session: WorkSession) -> some View {
        NavigationLink {
            LieuDetailView(place: place)
        } label: {
            PLTCard(isNow: true, tone: place.type.tone) {
                HStack(spacing: Theme.Spacing.m) {
                    Image(systemName: place.type.symbolName)
                        .font(.title3.weight(.semibold))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text("Tu y es, depuis \(Formatting.clock(session.startDate, calendar: session.calendar))")
                            .font(.subheadline.monospacedDigit())
                        Text(place.name)
                            .font(.system(.title2, design: .rounded).weight(.bold))
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: Theme.Spacing.s)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(palette.heroOn)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// Le problème le plus important, un bouton pour le corriger, un pour l'ignorer.
    private func auditCard(_ problems: [PlaceAuditProblem]) -> some View {
        let others: Int = max(0, problems.count - 1)
        return PLTCard {
            Label("À vérifier", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(palette.warning)
                .accessibilityAddTraits(.isHeader)
            if let problem = problems.first {
                Text(problem.message)
                    .font(.body)
                if others > 0 {
                    DOMention(text: "Encore \(DonneesText.plural(others, "autre point", "autres points"))")
                }
                Button(problem.fixTitle) {
                    PlaceFixActions.apply(problem.fix, context: context, undo: undoCenter, geofence: geofence)
                }
                .buttonStyle(.pltSecondary)
                Button("Ignorer ce point") { ignore(problem) }
                    .buttonStyle(.pltText)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func ignore(_ problem: PlaceAuditProblem) {
        let ids: Binding<Set<String>> = $ignoredAuditIDs
        ids.wrappedValue.insert(problem.id)
        PlaceAuditIgnore.save(ids.wrappedValue)
        undoCenter?.register(message: "Point ignoré") {
            ids.wrappedValue.remove(problem.id)
            PlaceAuditIgnore.save(ids.wrappedValue)
        }
    }

    private var contractPlaceUIDs: Set<UUID> {
        var uids: Set<UUID> = []
        for contract in contracts { for uid in contract.placeUIDs { uids.insert(uid) } }
        return uids
    }

    private func discoverySection(_ suggestions: [DiscoveredPlace], enlargements: [PlaceEnlargeProposal],
                                  decisions: [UUID: PlaceKindDecision]) -> some View {
        let discovery = geofence.discovery
        // Sans localisation, l'alerte du haut suffit : pas de titre au-dessus de rien.
        let hasContent: Bool = !locationDenied || discovery.error != nil || !suggestions.isEmpty || !enlargements.isEmpty

        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if hasContent { PLTSectionHeader(title: "Nouveaux lieux") }
            if let error = discovery.error {
                PLTBanner(kind: .error, title: "Découverte des lieux", message: error)
            }
            if discovery.needsPermissionRequest {
                PLTBanner(kind: .info,
                          title: "Active la découverte de lieux",
                          message: "La localisation repère tes arrêts longs.",
                          actionTitle: isRequestingLocation ? nil : "Autoriser la localisation",
                          action: isRequestingLocation ? nil : requestLocation)
            } else if !locationDenied && !discovery.canMonitorVisits {
                PLTBanner(kind: .warning,
                          title: "Découverte en pause",
                          message: "Il faut la localisation sur « Toujours ».",
                          actionTitle: "Réglages de l'iPhone",
                          action: openSettings)
            } else if !locationDenied && discovery.canMonitorVisits && !discovery.hasPreciseLocation {
                PLTBanner(kind: .warning,
                          title: "Position approximative",
                          message: "Active « Position exacte » pour séparer les lieux proches.",
                          actionTitle: "Réglages de l'iPhone",
                          action: openSettings)
            }

            if discovery.isMonitoring && discovery.hasRecentArrivalAwaitingDeparture() {
                DOMention(text: "Arrivée reçue, durée connue au départ.")
            }

            ForEach(enlargements, id: \.shape.placeID) { proposal in
                enlargeCard(proposal)
            }

            if suggestions.isEmpty {
                if discovery.isMonitoring && enlargements.isEmpty {
                    DOMention(text: "Aucun nouveau lieu repéré.")
                }
            } else {
                PLTListGroup {
                    ForEach(suggestions) { (candidate: DiscoveredPlace) in
                        suggestionRow(candidate, decision: decisions[candidate.id], lastID: suggestions.last?.id)
                    }
                }
            }
        }
    }

    private func settingsSection(discoveryActive: Bool) -> some View {
        let canMerge: Bool = places.count >= 2
        let hasIgnored: Bool = discoveryActive && geofence.discovery.hasIgnoredSuggestions(excluding: places)
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if canMerge || discoveryActive {
                PLTSectionHeader(title: "Réglages des lieux")
                PLTListGroup {
                    if discoveryActive {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Toggle("Identifier les lieux avec Plans", isOn: $automaticMapsLookup)
                                .frame(minHeight: 44)
                            DOMention(text: "Plans reçoit la position de ces arrêts.")
                        }
                        .padding(.horizontal, Theme.Spacing.m)
                        .padding(.vertical, Theme.Spacing.s)
                        if canMerge || hasIgnored { DODivider() }
                    }
                    if canMerge {
                        PLTRow(symbol: "arrow.triangle.merge", tone: .neutral, title: "Fusionner deux lieux", showsChevron: true,
                               showsSeparator: hasIgnored, action: { showsMerge = true })
                    }
                    if hasIgnored {
                        PLTRow(symbol: "eye", tone: .neutral, title: "Revoir les lieux ignorés", showsSeparator: false,
                               action: { geofence.discovery.restoreSuggestions() })
                    }
                }
            }
        }
    }

    /// L'arrêt, ce qui le prouve, puis la réponse en un toucher. La ligne ouvre le détail.
    private func suggestionRow(_ candidate: DiscoveredPlace, decision: PlaceKindDecision?, lastID: UUID?) -> some View {
        let discovery = geofence.discovery
        let type: PlaceType? = decision?.leaning
        let count = discovery.visitCount(for: candidate)
        let visits = count == 1 ? "1 passage" : "\(count) passages"
        let lastDate = candidate.arrivals.max()
        let recentVisit = lastDate.map { date in
            "\(PlaceFormat.dayLabel(date, now: Date(), calendar: .current)) à \(Formatting.clock(date, calendar: .current))"
        }
        let title = candidate.context?.name ?? candidate.context?.address ?? recentVisit ?? "Arrêt repéré"
        let address = candidate.context?.name == nil ? nil : candidate.context?.address
        let proof: String = decision?.facts.first ?? visits
        let buildings: String? = (candidate.mergedIDs?.count ?? 0) > 1 ? "\(candidate.mergedIDs?.count ?? 0) bâtiments réunis" : nil
        let subtitle = [address, buildings, proof]
            .compactMap { $0 }
            .joined(separator: " · ")

        return VStack(alignment: .leading, spacing: 0) {
            PLTRow(symbol: type?.symbolName ?? "questionmark.circle",
                   tone: type?.tone ?? .accent,
                   title: title,
                   subtitle: subtitle,
                   showsChevron: true,
                   showsSeparator: false,
                   action: { selectedSuggestion = candidate })
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text(decision?.question ?? PlaceKindClassifier.shortQuestion(nil))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                DOFlowLayout {
                    ForEach(PlaceSuggestionAnswer.answers(for: decision)) { (answer: PlaceSuggestionAnswer) in
                        DOPill(title: answer.title, isOn: answer.isGuess) { choose(answer, for: candidate) }
                    }
                    DOPill(title: "Autre") { selectedSuggestion = candidate }
                }
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.bottom, Theme.Spacing.m)
            if candidate.id != lastID { DODivider() }
        }
    }

    private func choose(_ answer: PlaceSuggestionAnswer, for candidate: DiscoveredPlace) {
        let isSaved: Bool = PlaceFixActions.confirm(candidate, type: answer.type, alsoWorksHere: answer.alsoWorksHere, context: context,
                                                    undo: undoCenter, geofence: geofence, discovery: geofence.discovery)
        if !isSaved { selectedSuggestion = candidate }
    }

    private func enlargeCard(_ proposal: PlaceEnlargeProposal) -> some View {
        let shape: PlaceEnlargeShape = proposal.shape
        return PLTCard {
            Label("Agrandir « \(shape.placeName) » ?", systemImage: "arrow.up.left.and.arrow.down.right")
                .font(.headline)
            Text("Un arrêt fréquent touche ce lieu. Nouveau rayon : \(Int(shape.radius.rounded())) m.")
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
            Button("Agrandir ce lieu") { applyEnlargement(proposal) }
                .buttonStyle(.pltSecondary)
            Button("Ne pas agrandir") { geofence.discovery.markHandled(proposal.memberIDs) }
                .buttonStyle(.pltText)
        }
    }

    private func applyEnlargement(_ proposal: PlaceEnlargeProposal) {
        let shape: PlaceEnlargeShape = proposal.shape
        guard let place = places.first(where: { $0.uid == shape.placeID }) else { return }
        let before: (latitude: Double, longitude: Double, radius: Double) = (place.latitude, place.longitude, place.radius)
        let uid: UUID = place.uid
        let ctx: ModelContext = context
        place.latitude = shape.latitude
        place.longitude = shape.longitude
        place.radius = PlaceRules.clampRadius(shape.radius)
        context.saveOrReport()
        geofence.discovery.markHandled(proposal.memberIDs)
        geofence.refreshMonitoredPlaces()
        let service: GeofenceService = geofence
        let memberIDs: [UUID] = proposal.memberIDs
        undoCenter?.register(message: "Lieu agrandi : \(shape.placeName)") {
            let all: [Place] = (try? ctx.fetch(FetchDescriptor<Place>())) ?? []
            if let found = all.first(where: { $0.uid == uid }) {
                found.latitude = before.latitude
                found.longitude = before.longitude
                found.radius = before.radius
                ctx.saveOrReport()
                Task { @MainActor in
                    service.discovery.markActive(memberIDs)
                    service.refreshMonitoredPlaces()
                }
            }
        }
    }

    private var headerEyebrow: String {
        if places.isEmpty { return "Aucun lieu" }
        return places.count == 1 ? "1 lieu" : "\(places.count) lieux"
    }

    private var listedPlaces: [Place] {
        let here: UUID? = currentSession?.place?.uid
        return places.filter { (p: Place) -> Bool in return p.uid != here }
    }

    private func savedPlacesSection(_ facts: [UUID: String]) -> some View {
        let listed: [Place] = listedPlaces
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if places.isEmpty {
                PLTEmptyState(symbol: "mappin.and.ellipse", title: "Aucun lieu",
                              message: "Tes heures se notent quand tu y es.",
                              actionTitle: "Ajouter un lieu",
                              action: { addPlace(here: false) })
            } else if !listed.isEmpty {
                PLTSectionHeader(title: listed.count == places.count ? "Tes lieux" : "Tes autres lieux")
                PLTListGroup {
                    ForEach(listed) { (place: Place) in
                        placeRow(place, fact: facts[place.uid], isLast: place.uid == listed.last?.uid)
                    }
                }
            }
            if !places.contains(where: { $0.type == .taf || ($0.type == .courses && $0.alsoWorksHere) }) {
                PLTBanner(kind: .info, title: "Pas encore de lieu de taf",
                          actionTitle: "J'y suis, l'ajouter",
                          action: { addPlace(here: true) })
            }
        }
    }

    private func placeRow(_ place: Place, fact: String?, isLast: Bool) -> some View {
        NavigationLink {
            LieuDetailView(place: place)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                PLTRow(symbol: place.type.symbolName,
                       tone: place.type.tone,
                       title: place.name,
                       subtitle: subtitle(for: place, fact: fact),
                       showsChevron: true,
                       showsSeparator: false)
                PlaceReliabilityBadge(place: place)
                if !isLast { DODivider() }
            }
        }
        .buttonStyle(.plain)
    }

    private func subtitle(for place: Place, fact: String?) -> String {
        let category = place.alsoWorksHere && place.type == .courses ? "Courses et travail" : place.type.title
        let notCounted = place.type == .courses && !place.alsoWorksHere ? ", pas compté" : ""
        let last = PlaceFormat.lastVisit(place.sessions.map(\.startDate).max(), now: Date(), calendar: .current)
        return ["\(category)\(notCounted)", fact, last].compactMap { (part: String?) -> String? in return part }.joined(separator: "\n")
    }

    private func requestLocation() {
        isRequestingLocation = true
        Task { @MainActor in
            await permissions.requestLocationAccess()
            locationDenied = LocationOnce.isDenied()
            geofence.discovery.refresh()
            isRequestingLocation = false
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
    }
}
