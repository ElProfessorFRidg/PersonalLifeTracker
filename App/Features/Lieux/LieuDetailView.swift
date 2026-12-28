import SwiftUI
import SwiftData
import MapKit

/// Feuilles ouvertes depuis la fiche d'un lieu.
private enum LieuSheet: String, Identifiable {
    case rename
    case move
    case merge

    var id: String { return rawValue }
}

/// Écran `lieu` (détail) : la carte de la zone, puis le panneau du lieu qui la recouvre.
/// Poussé dans la NavigationStack de l'onglet : pas de NavigationStack propre.
struct LieuDetailView: View {
    let place: Place

    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(ModuleStore.self) private var modules
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(GeofenceService.self) private var geofence: GeofenceService?
    @Query(sort: \Place.name) private var allPlaces: [Place]

    @AppStorage("plt.places.keptNames") private var keptNames: String = ""
    @State private var camera: MapCameraPosition
    @State private var confirmsDelete: Bool = false
    @State private var isDeleted: Bool = false
    @State private var sheet: LieuSheet?

    init(place: Place) {
        self.place = place
        _camera = State(initialValue: LieuDetailView.cameraPosition(for: place))
    }

    private static func cameraPosition(for place: Place) -> MapCameraPosition {
        let coordinate = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
        let span: Double = max(place.radius * 4, 300)
        return .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: span, longitudinalMeters: span))
    }

    private var coordinate: CLLocationCoordinate2D {
        return CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
    }

    private var touched: String? {
        let others: [PlaceRules.Zone] = allPlaces.filter { $0.id != place.id }.map { PlaceMapItem($0).zone }
        return PlaceViewRules.touchText(names: PlaceRules.overlappingNames(PlaceMapItem(place).zone, among: others))
    }

    private var typeBinding: Binding<PlaceType> {
        return Binding<PlaceType>(
            get: { place.type },
            set: { newValue in
                let previous: PlaceType = place.type
                place.type = newValue
                if newValue != .courses { place.alsoWorksHere = false }
                if previous != newValue {
                    PlaceKindStore.shared.recordChoice(key: "place-" + place.uid.uuidString,
                                                       latitude: place.latitude, longitude: place.longitude,
                                                       chosen: newValue, suggested: previous, patternKey: nil)
                }
                context.saveOrReport()
            })
    }

    private var radiusBinding: Binding<Double> {
        return Binding<Double>(
            get: { PlaceRules.clampRadius(place.radius) },
            set: { newValue in
                place.radius = PlaceRules.clampRadius(newValue)
            })
    }

    private var alsoWorksBinding: Binding<Bool> {
        return Binding<Bool>(
            get: { place.alsoWorksHere },
            set: { newValue in
                place.alsoWorksHere = newValue
                context.saveOrReport()
            })
    }

    private var sortedSessions: [WorkSession] {
        return place.sessions.sorted { $0.startDate > $1.startDate }
    }

    var body: some View {
        Group {
            if isDeleted {
                Color.clear
            } else {
                content
            }
        }
        .closesScreen(when: isDeleted)
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                zoneMap
                PLTSheetPanel {
                    summary
                    if PlaceNameCard.needsName(place, kept: keptNames) { PlaceNameCard(place: place) }
                    if modules.isActive("place_calibration") {
                        CalibrationCard(place: place)
                    }
                    // Ce que tu viens voir d'abord, les réglages de la zone ensuite.
                    if isCounted { weeksCard }
                    if isCounted || !place.sessions.isEmpty { sessionsSection }
                    if !isCounted { PlaceVisits(place: place) { LieuPassages(visits: loggedVisits($0)) } }
                    zoneCard
                    if place.type == .taf || place.type == .cours {
                        ToolGroup(spot: place.type == .taf ? .workPlace : .classPlace,
                                  screens: ["place_memos": { AnyView(BLMemosView(place: place.uid)) }])
                    }
                    actionsGroup
                }
                .padding(.top, -Theme.Radius.sheet)
            }
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle(place.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(palette.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .sheet(item: $sheet, onDismiss: {
            // Ce lieu a pu être absorbé par un autre : on quitte l'écran plutôt que d'afficher un lieu supprimé.
            if place.modelContext == nil {
                isDeleted = true
            }
        }) { (item: LieuSheet) in
            switch item {
            case .rename: LieuRenommerView(place: place)
            case .move: LieuDeplacerView(place: place)
            case .merge: LieuFusionView(preselected: [place.uid])
            }
        }
        .onChange(of: place.latitude) { recenter() }
        .onChange(of: place.longitude) { recenter() }
        .onChange(of: place.radius) { recenter() }
        .confirmationDialog("Supprimer ce lieu ?",
                            isPresented: $confirmsDelete,
                            titleVisibility: .visible) {
            Button("Supprimer ce lieu", role: .destructive) { deletePlace() }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Tes sessions restent, sans ce lieu.")
        }
    }

    private var isCounted: Bool { return place.type == .taf || place.type == .cours }

    // MARK: Carte

    private var zoneMap: some View {
        Map(position: $camera, interactionModes: []) {
            MapCircle(center: coordinate, radius: place.radius)
                .foregroundStyle(place.type.tone.chart(palette).opacity(0.3))
                .stroke(place.type.tone.chart(palette), lineWidth: 3)
            Marker(place.name, systemImage: place.type.symbolName, coordinate: coordinate)
                .tint(place.type.tone.color(palette))
        }
        // Le panneau recouvre le bas : la zone et la mention de Plans restent au-dessus.
        .safeAreaPadding(.bottom, Theme.Radius.sheet)
        .frame(height: 260)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Carte : \(place.name), zone de \(Int(place.radius.rounded())) mètres")
    }

    private func recenter() {
        camera = LieuDetailView.cameraPosition(for: place)
    }

    // MARK: Résumé

    private var summary: some View {
        let now: Date = Date()
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            DOFlowLayout {
                PLTChip(place.type.title, kind: place.type.defaultActivity.chipKind)
                if let session = sortedSessions.first(where: { $0.isOngoing }) {
                    PLTChip("Tu y es depuis \(Formatting.clock(session.startDate, calendar: session.calendar))",
                            kind: session.activity.chipKind)
                }
            }
            Text(place.name)
                .font(.system(.title, design: .rounded).weight(.bold))
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if !place.address.isEmpty {
                Text(place.address)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .textSelection(.enabled)
            }
            monthFigure(now: now)
            PlaceReliabilityBadge(place: place)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func monthFigure(now: Date) -> some View {
        let monthName: String = Formatting.formatter("MMMM", calendar: Calendar.current).string(from: now)
        if isCounted {
            let total: PlaceViewRules.MonthTotal = place.countedMonth(base: settings.calculationBase, now: now)
            PLTHeroFigure(Formatting.duration(seconds: total.seconds), suffix: "en \(monthName)")
                .foregroundStyle(palette.textPrimary)
            PLTHeroCaption(DonneesText.plural(total.visits, "session", "sessions") + ", "
                           + (total.hasProvisional ? "une heure à choisir" : settings.calculationBase.title.lowercased()))
            lastPassage(now: now)
        } else {
            PlaceVisits(place: place) { (events: [DetectionEvent]) in
                let count: Int = thisMonth(loggedVisits(events), now: now)
                PLTHeroFigure("\(count)", suffix: (count > 1 ? "passages en " : "passage en ") + monthName)
                    .foregroundStyle(palette.textPrimary)
            }
            let seconds: Int = sessionSecondsThisMonth(now: now)
            if seconds > 0 { PLTHeroCaption("\(Formatting.duration(seconds: seconds)) en session") }
            lastPassage(now: now)
        }
    }

    /// « Dernier passage : hier, 14:28 à 18:03 », comme dans la liste.
    private func lastPassage(now: Date) -> some View {
        PlaceVisits(place: place) { (events: [DetectionEvent]) in
            let passage: PlacePassage? = PlacePassageReader.last(place, events: events, discovery: geofence?.discovery, now: now)
            let text: String = PlacePassages.text(passage, isHere: false, now: now, calendar: Calendar.current)
            PLTHeroCaption(passage == nil ? text : "Dernier passage : " + text.prefix(1).lowercased() + text.dropFirst())
        }
    }

    private func sessionSecondsThisMonth(now: Date) -> Int {
        guard let month = Calendar.current.dateInterval(of: .month, for: now) else { return 0 }
        let mine: [WorkSession] = place.sessions.filter { $0.isConfirmed && $0.startDate >= month.start && $0.startDate < month.end }
        return mine.reduce(0) { (sum: Int, s: WorkSession) -> Int in
            return sum + s.worked(base: settings.calculationBase, now: now).seconds
        }
    }

    // MARK: Zone

    private var zoneCard: some View {
        PLTCard {
            PlaceRadiusSlider(radius: radiusBinding, onCommit: {
                context.saveOrReport()
                geofence?.refreshMonitoredPlaces()
            })
            if let touched = touched {
                PlaceTouchLabel(text: touched)
            }
            DODivider()
            PLTPickerRow("Type", selection: typeBinding) {
                ForEach(PlaceType.allCases) { (t: PlaceType) in
                    Text(t.title).tag(t)
                }
            }
            if place.type == .courses {
                Toggle("J'y travaille aussi", isOn: alsoWorksBinding)
                    .frame(minHeight: 44)
            }
            // « Taf » et « Cours » disent déjà que les heures comptent.
            if !isCounted { DOMention(text: place.type.usageDescription(alsoWorksHere: place.alsoWorksHere)) }
        }
    }

    // MARK: Passages

    private func loggedVisits(_ events: [DetectionEvent]) -> [DetectionEvent] {
        let noted: [DetectionEvent] = events.filter {
            if $0.kind == .visitNoted { return true }
            // Older builds distinguished arrivals and later classifications by their journal text.
            return $0.detail.hasPrefix("Visite notée") || $0.detail.hasPrefix("Lieu de courses : visite notée")
        }
        let kept: Set<Date> = Set(DetectionPlanning.visits(noted: noted.map { $0.date },
                                                           entries: events.filter { $0.kind == .regionEntered }.map { $0.date },
                                                           exits: events.filter { $0.kind == .regionExited }.map { $0.date }))
        return noted.filter { kept.contains($0.date) }
    }

    private func thisMonth(_ visits: [DetectionEvent], now: Date) -> Int {
        guard let month = Calendar.current.dateInterval(of: .month, for: now) else { return 0 }
        return visits.filter { $0.date >= month.start && $0.date < month.end }.count
    }

    // MARK: Sessions

    /// Tes heures ici, semaine par semaine.
    @ViewBuilder
    private var weeksCard: some View {
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let weeks: [PlaceWeek] = PlaceHistory.weeks(place.sessions.map { $0.historyItem(base: settings.calculationBase, now: now) }, now: now, calendar: calendar)
        if !weeks.isEmpty {
            BarresCarte(title: "Heures par semaine", items: weeks.enumerated().map { (index: Int, week: PlaceWeek) -> PLTBarItem in
                let day: DateComponents = calendar.dateComponents([.day, .month], from: week.start)
                let hours: String = Formatting.duration(seconds: week.seconds)
                let isNow: Bool = index == weeks.count - 1
                return PLTBarItem(id: index, label: "\(day.day ?? 1)/\(day.month ?? 1)", done: Double(week.seconds), isCurrent: isNow,
                                  summary: isNow ? "Cette semaine, \(hours)" : "Semaine du \(DonneesText.day(week.start, calendar: calendar)), \(hours)")
            }, tone: place.type.tone) { EmptyView() }
        }
    }

    private var sessionsSection: some View {
        let all: [WorkSession] = sortedSessions
        let recent: [WorkSession] = Array(all.prefix(5))
        let hasMore: Bool = all.count > recent.count
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Dernières sessions")
            if recent.isEmpty {
                DOMention(text: "Aucune session.")
            } else {
                PLTListGroup {
                    ForEach(recent) { (session: WorkSession) in
                        NavigationLink {
                            SessionByID(id: session.uid)
                        } label: {
                            PlaceSessionRow(session: session, isLast: session.id == recent.last?.id && !hasMore)
                        }
                        .buttonStyle(.pltRow)
                    }
                    if hasMore {
                        NavigationLink { LieuSessionsView(place: place) } label: {
                            PLTRow(title: "Toutes les sessions", value: "\(all.count)", showsChevron: true, showsSeparator: false)
                        }
                        .buttonStyle(.pltRow)
                    }
                }
            }
        }
    }

    // MARK: Actions

    private var actionsGroup: some View {
        PLTListGroup {
            PLTRow(symbol: "pencil", tone: .neutral, title: "Renommer", showsChevron: true, action: { sheet = .rename })
            PLTRow(symbol: "mappin.and.ellipse", tone: .neutral, title: "Déplacer", showsChevron: true, action: { sheet = .move })
            PLTRow(symbol: "arrow.triangle.merge", tone: .neutral, title: "Fusionner avec un autre lieu", showsChevron: true,
                   action: { sheet = .merge })
            PLTRow(symbol: "trash", tone: .danger, title: "Supprimer ce lieu", showsSeparator: false, action: { confirmsDelete = true })
        }
    }

    private func deletePlace() {
        isDeleted = true
        PlaceFixActions.delete(place, context: context, undo: undoCenter)
    }
}

/// Le journal d'un lieu, lu à part : une recherche recréée par l'écran entier le redessine en boucle.
private struct PlaceVisits<Content: View>: View {
    @Query private var events: [DetectionEvent]
    private let content: ([DetectionEvent]) -> Content

    init(place: Place, @ViewBuilder content: @escaping ([DetectionEvent]) -> Content) {
        self.content = content
        let uid: UUID? = place.uid
        let kinds: [String] = [DetectionEventKind.arrivalConfirmed, .visitNoted, .regionEntered, .regionExited].map { $0.rawValue }
        _events = Query(filter: #Predicate<DetectionEvent> {
            $0.placeUID == uid && kinds.contains($0.kindRaw)
        }, sort: [SortDescriptor(\DetectionEvent.date, order: .reverse)])
    }

    var body: some View {
        content(events)
    }
}

private struct LieuPassages: View {
    let visits: [DetectionEvent]

    var body: some View {
        let recent: [DetectionEvent] = Array(visits.prefix(5))
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Derniers passages détectés")
            if recent.isEmpty {
                DOMention(text: "Aucun passage.")
            } else {
                PLTListGroup {
                    ForEach(recent) { (visit: DetectionEvent) in
                        PLTRow(title: PlaceFormat.dayLabel(visit.date, now: Date(), calendar: .current),
                               value: Formatting.clock(visit.date, calendar: .current),
                               showsSeparator: visit.id != recent.last?.id)
                    }
                }
            }
        }
    }
}
