import SwiftUI
import SwiftData
import UIKit

/// Onglet Lieux : ce qu'il y a à ajouter d'abord (là où tu es, les arrêts repérés, ce qui manque), puis la carte et la liste.
struct LieuxView: View {
    @Environment(GeofenceService.self) private var geofence
    @Environment(ModuleStore.self) private var modules
    @Environment(AppSettings.self) private var settings
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \Place.name) private var places: [Place]
    @Query private var contracts: [Contract]
    /// Journal des zones : seule trace d'un passage chez toi ou aux courses.
    @Query private var zoneEvents: [DetectionEvent]
    /// Lu pour que l'écran suive le planning : c'est lui qui dit où est le taf.
    @Query private var shifts: [PlannedShift]
    @Query(filter: #Predicate<WorkSession> { $0.endDate == nil }, sort: \WorkSession.startDate, order: .reverse)
    private var openSessions: [WorkSession]
    @AppStorage("plt.discovery.automaticMapsLookup") private var automaticMapsLookup = false
    /// Domicile, taf ou cours que tu ne veux pas ajouter, séparés par des virgules.
    @AppStorage("plt.places.hiddenMissing") private var hiddenMissing: String = ""
    @AppStorage("plt.places.keptNames") private var keptNames: String = ""
    @StateObject private var locator: LocationOnce = LocationOnce()
    @State private var lastLook: Date?
    @State private var showsAdd = false
    @State private var showsMerge = false
    @State private var showsAllProposals = false
    @State private var missingSlot: OnboardingPlaceSlot?
    @State private var openedPlace: Place?
    @State private var ignoredAuditIDs: Set<String> = PlaceAuditIgnore.load()
    @State private var permissions = PermissionRequester()
    @State private var isRequestingLocation = false
    @State private var locationDenied = false
    @State private var selectedSuggestion: DiscoveredPlace?

    /// Au-delà, les cartes repoussent trop loin la liste de tes lieux.
    private static let shownProposals: Int = 3

    init() {
        let kinds: [String] = PlacePassageReader.kinds
        var recent: FetchDescriptor<DetectionEvent> = FetchDescriptor<DetectionEvent>(
            predicate: #Predicate<DetectionEvent> { kinds.contains($0.kindRaw) },
            sortBy: [SortDescriptor(\DetectionEvent.date, order: .reverse)])
        // Plusieurs semaines de passages : le dernier de chaque lieu est dedans.
        recent.fetchLimit = 300
        _zoneEvents = Query(recent)
    }

    /// Tout ce que l'écran propose d'ajouter, lu en une fois.
    private struct Offer {
        var here: PlaceHere? = nil
        var spot: PlaceHereSpot? = nil
        var proposals: [PlaceProposal] = []
        var missing: [OnboardingPlaceSlot] = []
        /// Lieu enregistré où ta position vient d'être lue.
        var herePlace: UUID? = nil
    }

    var body: some View {
        let discovery = geofence.discovery
        let discoveryActive = modules.isActive("place_discovery")
        let reading: PlaceReading = discovery.reading(places: places, contractPlaceUIDs: contractPlaceUIDs)
        let plan: PlaceSuggestionPlan = reading.plan
        let problems: [PlaceAuditProblem] = visibleProblems(reading)
        let suggestions: [DiscoveredPlace] = plan.suggestions.map { (i: PlaceSuggestionItem) -> DiscoveredPlace in return i.suggestion }
        let offer: Offer = self.offer(reading, suggestions: suggestions, isActive: discoveryActive)

        PLTScreen(title: "Lieux", hidesNavigationBar: true) {
            PLTRootHeader(eyebrow: headerEyebrow, title: "Lieux") { addButton }
            locationStatus(discoveryActive: discoveryActive)
            if let session = currentSession, let place = session.place {
                currentPlaceCard(place, session: session)
            }
            if discoveryActive {
                proposalsSection(offer.proposals, isQuiet: plan.enlargements.isEmpty)
            }
            if !offer.missing.isEmpty { missingSection(offer.missing) }
            if discoveryActive {
                ForEach(plan.enlargements, id: \.shape.placeID) { (proposal: PlaceEnlargeProposal) in
                    enlargeCard(proposal)
                }
            }
            if !problems.isEmpty {
                auditCard(problems)
            }
            if let unnamed = places.first(where: { (p: Place) -> Bool in return PlaceNameCard.needsName(p, kept: keptNames) }) {
                PlaceNameCard(place: unnamed).id(unnamed.uid)
            }
            if !places.isEmpty {
                PlacesOverviewMap(items: places.map { PlaceMapItem($0) }, onOpen: { (uid: UUID) in open(uid) })
            }
            savedPlacesSection(here: offer.herePlace, presence: offer.here.map { PlacePassageText.presence($0, now: Date(), calendar: Calendar.current) }, isAlone: offer.proposals.isEmpty && offer.missing.isEmpty)
            settingsSection(discoveryActive: discoveryActive, hasIgnored: discoveryActive && (plan.ignoredCount > 0 || offer.spot == .ignored))
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: offer.proposals.map { $0.id })
        .sheet(isPresented: $showsAdd) {
            LieuAjoutView()
        }
        .sheet(isPresented: $showsMerge) {
            LieuFusionView()
        }
        .sheet(item: $selectedSuggestion) { candidate in
            DiscoveredPlaceCard(candidate: candidate, discovery: discovery, contractPlaceUIDs: contractPlaceUIDs)
        }
        .sheet(item: $missingSlot) { (slot: OnboardingPlaceSlot) in
            SetupStepSheet { OnboardingPlacePage(slot: slot, permissions: permissions, onDone: { missingSlot = nil }) }
        }
        .navigationDestination(item: $openedPlace) { (place: Place) in LieuDetailView(place: place) }
        .task(id: lookupKey(suggestions, offer: offer)) { await lookUp(suggestions, offer: offer) }
        .onAppear { lookAround() }
        .onReceive(locator.$state) { (state: LocationOnce.State) in
            if case .located = state, let fix = locator.fix { geofence.discovery.note(fix) }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                locationDenied = LocationOnce.isDenied()
                discovery.refresh()
                lookAround()
            }
        }
    }

    // MARK: Ce qu'il y a à ajouter

    private func offer(_ reading: PlaceReading, suggestions: [DiscoveredPlace], isActive: Bool) -> Offer {
        let now: Date = Date()
        let known: Set<OnboardingPlaceSlot> = Set(OnboardingPlaces.bySlot(places).keys)
        let missing: [OnboardingPlaceSlot] = OnboardingFlow.missingPlaces(known: known, enabledModules: modules.enabledIDs, hidden: hiddenSlots)
        var result: Offer = Offer()
        if isActive {
            let discovery: PlaceDiscovery = geofence.discovery
            // Une session en cours dit déjà où tu es.
            if currentSession == nil {
                result.here = PlaceHereRules.here(fix: locator.fix, arrival: discovery.arrivalInProgress(now: now, maxAge: PlaceStayRules.confirmedMaxAge),
                                                  track: discovery.track, now: now)
            }
            result.spot = result.here.map { (h: PlaceHere) -> PlaceHereSpot in
                return PlaceHereRules.spot(h, places: zones, suggestions: suggestions, stops: discovery.candidates)
            }
            // En vacances, l'endroit où tu es ne demande rien. « Ajouter » reste là si tu veux le garder.
            if let away = result.here, result.spot == .new, reading.hint != .taf, reading.hint != .cours,
               PlaceTripRules.isAway(latitude: away.latitude, longitude: away.longitude, places: zones) {
                result.spot = .away
            }
            result.herePlace = result.here.flatMap { (h: PlaceHere) -> UUID? in
                return h.isSeenNow ? PlaceHereRules.savedPlace(h, places: zones) : nil
            }
            let context: DiscoveredPlaceContext? = result.here.flatMap { (h: PlaceHere) -> DiscoveredPlaceContext? in
                return PlaceHereRules.nearest(h, in: discovery.candidates)?.context
            }
            result.proposals = PlaceProposalRules.proposals(
                suggestions: suggestions, decisions: reading.decisions, here: result.here, spot: result.spot, hereContext: context,
                hint: reading.hint, missing: missing.map { (s: OnboardingPlaceSlot) -> PlaceType in return s.type }, now: now,
                calendar: Calendar.current)
        }
        result.missing = PlaceProposalRules.unproposed(missing, proposals: result.proposals)
        return result
    }

    /// Zones de tes lieux, sans leurs sessions : c'est tout ce qu'il faut pour savoir si tu es dedans.
    private var zones: [PlaceSnapshot] {
        return places.map { (p: Place) -> PlaceSnapshot in
            return PlaceSnapshot(id: p.uid, name: p.name, type: p.type, latitude: p.latitude, longitude: p.longitude, radius: p.radius,
                                 alsoWorksHere: p.alsoWorksHere, sessionCount: 0)
        }
    }

    private var hiddenSlots: Set<OnboardingPlaceSlot> {
        return Set(hiddenMissing.components(separatedBy: ",").compactMap { (raw: String) -> OnboardingPlaceSlot? in
            return OnboardingPlaceSlot(rawValue: raw)
        })
    }

    /// Une seule lecture de la position, à l'ouverture de l'onglet et seulement si elle est déjà autorisée.
    private func lookAround() {
        let now: Date = Date()
        guard modules.isActive("place_discovery"), currentSession == nil, LocationOnce.isAllowed() else { return }
        if let last = lastLook, now.timeIntervalSince(last) < PlaceHereRules.refreshAfter { return }
        lastLook = now
        locator.request()
    }

    /// Change quand il y a un nouvel endroit à chercher. Vide tant que la recherche automatique est coupée.
    private func lookupKey(_ suggestions: [DiscoveredPlace], offer: Offer) -> [String] {
        guard automaticMapsLookup else { return [] }
        var key: [String] = suggestions.map { (s: DiscoveredPlace) -> String in return s.id.uuidString }.sorted()
        if let here = offer.here, offer.spot == .new { key.append(String(format: "%.3f %.3f", here.latitude, here.longitude)) }
        return key
    }

    private func lookUp(_ suggestions: [DiscoveredPlace], offer: Offer) async {
        guard automaticMapsLookup else { return }
        let discovery: PlaceDiscovery = geofence.discovery
        var pending: [DiscoveredPlace] = Array(suggestions.filter { (s: DiscoveredPlace) -> Bool in return s.context == nil }.prefix(5))
        if let here = offer.here, offer.spot == .new { pending.insert(discovery.stop(at: here), at: 0) }
        for candidate in pending {
            guard !Task.isCancelled else { return }
            await discovery.enrich(candidate)
        }
    }

    /// En très grand texte, le mot se couperait à côté du titre : le même « + » rond que les autres onglets.
    @ViewBuilder
    private var addButton: some View {
        if typeSize.isAccessibilitySize {
            PLTIconButton(systemName: "plus", label: "Ajouter un lieu") { showsAdd = true }
        } else {
            Button(action: { showsAdd = true }) {
                Label("Ajouter", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.accent)
                    .lineLimit(1)
                    .padding(.horizontal, Theme.Spacing.m)
                    .frame(minHeight: 44)
                    .background(palette.accentSoft, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ajouter un lieu")
        }
    }

    @ViewBuilder
    private func proposalsSection(_ proposals: [PlaceProposal], isQuiet: Bool) -> some View {
        let shown: [PlaceProposal] = showsAllProposals ? proposals : Array(proposals.prefix(LieuxView.shownProposals))
        let status: String? = proposals.isEmpty && isQuiet ? quietStatus : nil
        if let error = geofence.discovery.error {
            PLTBanner(kind: .error, title: "Découverte des lieux", message: error)
        }
        if let status = status {
            DOMention(text: status)
        }
        if !proposals.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "Nouveaux lieux")
                ForEach(shown) { (proposal: PlaceProposal) in
                    PlaceProposalCard(proposal: proposal, isFirst: proposal.id == proposals.first?.id,
                                      onAnswer: { (answer: PlaceSuggestionAnswer) in choose(answer, for: proposal) },
                                      onOpen: { selectedSuggestion = stop(of: proposal) },
                                      onIgnore: { ignore(proposal) })
                }
                if shown.count < proposals.count {
                    Button("Voir \(DonneesText.plural(proposals.count - shown.count, "autre lieu", "autres lieux"))") { showsAllProposals = true }
                        .buttonStyle(.pltSecondary)
                }
            }
        }
    }

    /// Rien à proposer : une ligne dit où ça en est. Sans la localisation, l'alerte du haut suffit.
    private var quietStatus: String? {
        if locator.state == .locating { return "Recherche de ta position" }
        return geofence.discovery.isMonitoring ? "Aucun nouveau lieu repéré." : nil
    }

    /// Domicile, taf ou cours pas encore ajoutés, et que rien de repéré ne laisse deviner.
    private func missingSection(_ slots: [OnboardingPlaceSlot]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "À ajouter", actionTitle: "Masquer", action: { hide(slots) })
            PLTListGroup {
                ForEach(slots) { (slot: OnboardingPlaceSlot) in
                    PLTRow(symbol: slot.type.symbolName, tone: slot.type.tone, title: slot.title, showsChevron: true,
                           showsSeparator: slot != slots.last, action: { missingSlot = slot })
                }
            }
        }
    }

    private func hide(_ slots: [OnboardingPlaceSlot]) {
        let before: String = hiddenMissing
        let hidden: Binding<String> = $hiddenMissing
        let all: Set<OnboardingPlaceSlot> = hiddenSlots.union(slots)
        hidden.wrappedValue = all.map { (s: OnboardingPlaceSlot) -> String in return s.rawValue }.sorted().joined(separator: ",")
        undoCenter?.register(message: "Rappel masqué") { hidden.wrappedValue = before }
    }

    /// L'arrêt derrière une carte. Pour l'endroit où tu es, il est créé à ce moment-là.
    private func stop(of proposal: PlaceProposal) -> DiscoveredPlace? {
        if let known = proposal.stop { return known }
        return proposal.here.map { (h: PlaceHere) -> DiscoveredPlace in return geofence.discovery.stop(at: h) }
    }

    private func choose(_ answer: PlaceSuggestionAnswer, for proposal: PlaceProposal) {
        guard let found = stop(of: proposal) else { return }
        let isSaved: Bool = PlaceFixActions.confirm(found, type: answer.type, alsoWorksHere: answer.alsoWorksHere, context: context,
                                                    undo: undoCenter, geofence: geofence, discovery: geofence.discovery)
        if !isSaved { selectedSuggestion = found }
    }

    private func ignore(_ proposal: PlaceProposal) {
        guard let found = stop(of: proposal) else { return }
        PlaceFixActions.ignore(found, shownType: proposal.guess?.type, discovery: geofence.discovery, undo: undoCenter)
    }

    // MARK: Localisation

    /// Un seul message : ce qui empêche de repérer tes lieux, et comment le régler.
    @ViewBuilder
    private func locationStatus(discoveryActive: Bool) -> some View {
        let discovery: PlaceDiscovery = geofence.discovery
        if locationDenied {
            PLTBanner(kind: .error,
                      title: "Localisation désactivée",
                      message: "Tes arrivées ne sont plus détectées.",
                      actionTitle: "Réglages de l'iPhone",
                      action: openSettings)
        } else if discoveryActive && discovery.needsPermissionRequest {
            PLTBanner(kind: .info,
                      title: "Autorise la localisation pour repérer tes lieux",
                      actionTitle: isRequestingLocation ? nil : "Autoriser la localisation",
                      action: isRequestingLocation ? nil : requestLocation)
        } else if discoveryActive && !discovery.canMonitorVisits {
            PLTBanner(kind: .warning,
                      title: "Découverte en pause",
                      message: "Il faut la localisation sur « Toujours ».",
                      actionTitle: "Réglages de l'iPhone",
                      action: openSettings)
        } else if discoveryActive && !discovery.hasPreciseLocation {
            PLTBanner(kind: .warning,
                      title: "Position approximative",
                      message: "Active « Position exacte » pour séparer les lieux proches.",
                      actionTitle: "Réglages de l'iPhone",
                      action: openSettings)
        }
    }

    // MARK: À vérifier

    private func visibleProblems(_ reading: PlaceReading) -> [PlaceAuditProblem] {
        let found: [PlaceAuditProblem] = reading.problems + (shifts.isEmpty ? [] : geofence.discovery.unplannedProblems())
        return found.filter { (p: PlaceAuditProblem) -> Bool in return !ignoredAuditIDs.contains(p.id) }
    }

    /// La session en cours dans un lieu : le lieu où tu es.
    private var currentSession: WorkSession? {
        return openSessions.first { (s: WorkSession) -> Bool in return s.place != nil }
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

    // MARK: Réglages

    private func settingsSection(discoveryActive: Bool, hasIgnored: Bool) -> some View {
        let canMerge: Bool = places.count >= 2
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if canMerge || discoveryActive {
                PLTSectionHeader(title: "Réglages des lieux")
                PLTListGroup {
                    if discoveryActive {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Toggle("Identifier les lieux avec Plans", isOn: $automaticMapsLookup)
                                .frame(minHeight: 44)
                            DOMention(text: "Plans reçoit leur position.")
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

    /// Le lieu où tu es d'abord. Avec une session en cours, il a déjà sa carte.
    private func listedPlaces(here: UUID?) -> [Place] {
        let current: UUID? = currentSession?.place?.uid
        let others: [Place] = places.filter { (p: Place) -> Bool in return p.uid != current }
        return others.filter { (p: Place) -> Bool in return p.uid == here } + others.filter { (p: Place) -> Bool in return p.uid != here }
    }

    /// `isAlone` : aucun lieu à proposer non plus.
    @ViewBuilder
    private func savedPlacesSection(here: UUID?, presence: String?, isAlone: Bool) -> some View {
        let listed: [Place] = listedPlaces(here: here)
        let now: Date = Date()
        let seconds: [UUID: Int] = Dictionary(listed.map { (p: Place) -> (UUID, Int) in
            return (p.uid, p.countedMonth(base: settings.calculationBase, now: now).seconds)
        }, uniquingKeysWith: { (first: Int, _: Int) -> Int in return first })
        let events: [UUID?: [DetectionEvent]] = Dictionary(grouping: zoneEvents, by: { (e: DetectionEvent) -> UUID? in return e.placeUID })
        if places.isEmpty && isAlone {
            PLTEmptyState(symbol: "mappin.and.ellipse", title: "Aucun lieu",
                          message: "Tes heures se notent quand tu y es.",
                          actionTitle: "Ajouter un lieu",
                          action: { showsAdd = true })
        } else if !listed.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                HStack(alignment: .firstTextBaseline) {
                    PLTSectionHeader(title: listed.count == places.count ? "Tes lieux" : "Tes autres lieux")
                    // Titre de la colonne des heures.
                    if seconds.values.contains(where: { (s: Int) -> Bool in return s > 0 }) {
                        Text(DonneesText.capitalized(Formatting.formatter("MMMM", calendar: Calendar.current).string(from: now)))
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                PLTListGroup {
                    ForEach(listed) { (place: Place) in
                        PlaceRow(place: place,
                                 passage: PlacePassageReader.last(place, events: events[place.uid] ?? [], discovery: geofence.discovery, now: now),
                                 isHere: place.uid == here, presence: presence, monthSeconds: seconds[place.uid] ?? 0, isLast: place.uid == listed.last?.uid)
                    }
                }
            }
        }
    }

    /// Ouvert depuis son épingle sur la carte.
    private func open(_ uid: UUID) {
        openedPlace = places.first { (p: Place) -> Bool in return p.uid == uid }
    }

    private func requestLocation() {
        isRequestingLocation = true
        Task { @MainActor in
            await permissions.requestLocationAccess()
            locationDenied = LocationOnce.isDenied()
            geofence.discovery.refresh()
            isRequestingLocation = false
            lookAround()
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
    }
}
