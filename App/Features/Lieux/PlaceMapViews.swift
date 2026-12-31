import SwiftUI
import MapKit
import CoreLocation
import UIKit

/// Un lieu dessiné sur une carte : son nom, sa zone et la couleur de son type.
struct PlaceMapItem: Identifiable {
    let id: UUID
    let name: String
    let type: PlaceType
    let latitude: Double
    let longitude: Double
    let radius: Double
    let icon: PlaceIcon

    init(_ place: Place) {
        id = place.uid
        name = place.name
        type = place.type
        latitude = place.latitude
        longitude = place.longitude
        radius = place.radius
        icon = place.icon
    }

    var family: PlaceIconFamily { return PlaceIcons.family(icon, type: type) }

    var coordinate: CLLocationCoordinate2D {
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var zone: PlaceRules.Zone {
        return PlaceRules.Zone(name: name, latitude: latitude, longitude: longitude, radius: radius)
    }
}

/// Carte commune de tous les lieux, chacun avec sa zone.
struct PlacesOverviewMap: View {
    @State private var camera: MapCameraPosition = .automatic
    let items: [PlaceMapItem]
    /// Une épingle touchée ouvre son lieu.
    let onOpen: (UUID) -> Void

    var body: some View {
        // Un doigt fait défiler la page, deux zooment.
        Map(position: $camera, interactionModes: [.zoom]) {
            ForEach(items) { (item: PlaceMapItem) in
                MapCircle(center: item.coordinate, radius: item.radius)
                    .foregroundStyle(item.family.color.opacity(0.25))
                    .stroke(item.family.color, lineWidth: 2)
            }
            // Après les zones : un repère n'est jamais caché sous celle du voisin.
            ForEach(items) { (item: PlaceMapItem) in
                Annotation(item.name, coordinate: item.coordinate, anchor: .bottom) {
                    Button(action: { onOpen(item.id) }) { PlacePin(item.icon, family: item.family, side: 34) }
                        .buttonStyle(.plain)
                }
            }
        }
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Carte de tes lieux : " + items.map { (i: PlaceMapItem) -> String in return i.name }.joined(separator: ", "))
    }
}

/// Un endroit en aperçu, sans geste : les rues et les commerces autour suffisent à le reconnaître.
struct PlaceSpotMap: View {
    let latitude: Double
    let longitude: Double
    var type: PlaceType? = nil
    var stop: DiscoveredPlace? = nil

    var body: some View {
        let spot: CLLocationCoordinate2D = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        let region: MKCoordinateRegion = MKCoordinateRegion(center: spot, latitudinalMeters: 260, longitudinalMeters: 260)
        let title: String = ""
        let icon: PlaceIcon = PlaceIcons.icon(stop: stop, guess: type)
        return Map(position: .constant(MapCameraPosition.region(region)), interactionModes: []) {
            Annotation(title, coordinate: spot, anchor: .bottom) {
                PlacePin(icon, family: PlaceIcons.family(icon, type: type ?? .autre))
            }
        }
        .frame(height: 140)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
        .allowsHitTesting(false)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Carte de l'endroit")
    }
}

/// Position d'un lieu : la carte glisse sous une épingle fixe, recherche d'adresse, rayon en direct.
struct PlacePositionEditor: View {
    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var locator: LocationOnce = LocationOnce()
    @State private var camera: MapCameraPosition
    @State private var hits: [PlaceAddressHit] = []
    @State private var searchMessage: String?
    @State private var isSearching: Bool = false
    @State private var search: Task<Void, Never>?

    @Binding private var center: CLLocationCoordinate2D
    @Binding private var radius: Double
    @Binding private var address: String
    @Binding private var positionChosen: Bool
    /// Nom du commerce ou de l'école choisi dans la recherche.
    @Binding private var foundName: String?
    private let others: [PlaceMapItem]
    private let tone: PLTTone
    private let startsAtUser: Bool

    /// `startsAtUser` : centre sur la position si elle est déjà autorisée.
    init(center: Binding<CLLocationCoordinate2D>, radius: Binding<Double>, address: Binding<String>, positionChosen: Binding<Bool>,
         foundName: Binding<String?> = .constant(nil), others: [PlaceMapItem], tone: PLTTone, startsAtUser: Bool) {
        _center = center
        _radius = radius
        _address = address
        _positionChosen = positionChosen
        _foundName = foundName
        _camera = State(initialValue: PlacePositionEditor.camera(at: center.wrappedValue))
        self.others = others
        self.tone = tone
        self.startsAtUser = startsAtUser
    }

    private static func camera(at coordinate: CLLocationCoordinate2D) -> MapCameraPosition {
        return .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 700, longitudinalMeters: 700))
    }

    private var touched: String? {
        guard positionChosen else { return nil }
        let candidate: PlaceRules.Zone = PlaceRules.Zone(name: "", latitude: center.latitude, longitude: center.longitude, radius: radius)
        return PlaceViewRules.touchText(names: PlaceRules.overlappingNames(candidate, among: others.map { $0.zone }))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            pinMap
            locationFeedback
            addressSearch
            PLTCard {
                PlaceRadiusSlider(radius: $radius, onCommit: { })
                if let touched = touched {
                    PlaceTouchLabel(text: touched)
                }
            }
        }
        .task { locateOnOpen() }
        .onChange(of: locator.state) { (_: LocationOnce.State, state: LocationOnce.State) in
            if case .located(let latitude, let longitude) = state {
                foundName = nil
                move(to: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
            }
        }
        .onChange(of: scenePhase) { (_: ScenePhase, phase: ScenePhase) in
            // Retour des réglages iOS avec la localisation rendue : la carte se recentre et l'alerte part.
            if phase == .active && locator.state == .denied && !LocationOnce.isDenied() { locator.request() }
        }
        .onDisappear { search?.cancel() }
    }

    // MARK: Carte

    private var pinMap: some View {
        ZStack {
            Map(position: $camera) {
                ForEach(others) { (item: PlaceMapItem) in
                    MapCircle(center: item.coordinate, radius: item.radius)
                        .foregroundStyle(palette.textSecondary.opacity(0.15))
                        .stroke(palette.textSecondary, lineWidth: 1)
                    Annotation(item.name, coordinate: item.coordinate, anchor: .bottom) {
                        PlacePin(item.icon, family: item.family, side: 26)
                    }
                }
                MapCircle(center: center, radius: radius)
                    .foregroundStyle(tone.chart(palette).opacity(0.25))
                    .stroke(tone.chart(palette), lineWidth: 3)
            }
            .onMapCameraChange(frequency: .continuous) { (mapContext: MapCameraUpdateContext) in
                guard camera.positionedByUser else { return }
                center = mapContext.region.center
                if !positionChosen { positionChosen = true }
                if foundName != nil { foundName = nil }
            }
            .accessibilityLabel("Carte, épingle au centre, zone de \(Int(radius.rounded())) mètres")
            // Épingle fixe : sa pointe est au centre de la carte.
            Image(systemName: "mappin")
                .font(.largeTitle)
                .foregroundStyle(tone.color(palette))
                .offset(y: -18)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Button(action: { locator.request() }) {
                Label("Ici", systemImage: "location.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .padding(.horizontal, Theme.Spacing.m)
                    .frame(minHeight: 44)
                    .background(palette.surfaceRaised, in: Capsule())
                    .overlay { Capsule().strokeBorder(palette.edge, lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Centrer sur ma position")
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(Theme.Spacing.s)
        }
        .frame(height: 300)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func move(to coordinate: CLLocationCoordinate2D) {
        center = coordinate
        positionChosen = true
        camera = PlacePositionEditor.camera(at: coordinate)
    }

    private func locateOnOpen() {
        guard case .idle = locator.state else { return }
        if startsAtUser && LocationOnce.isAllowed() {
            locator.request()
        } else if !positionChosen, let near = others.first {
            // Sans position, la carte s'ouvre près d'un lieu déjà connu.
            center = near.coordinate
            camera = PlacePositionEditor.camera(at: near.coordinate)
        }
    }

    @ViewBuilder
    private var locationFeedback: some View {
        switch locator.state {
        case .denied:
            PLTBanner(kind: .warning, title: "Localisation refusée",
                      actionTitle: "Réglages de l'iPhone", action: { openSettings() })
        case .failed:
            PLTBanner(kind: .info, title: "Position introuvable", actionTitle: "Réessayer", action: { locator.request() })
        case .locating:
            DOMention(text: "Recherche de ta position")
        case .idle, .located:
            EmptyView()
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    // MARK: Adresse

    private var addressSearch: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                PLTTextField("Adresse (facultative)", text: $address)
                    .textContentType(.fullStreetAddress)
                    .submitLabel(.search)
                    .textFieldStyle(.plt)
                    .accessibilityLabel("Adresse du lieu, facultative")
                    .onSubmit { startSearch() }
                    .onChange(of: address) { resetSearch() }
                PLTIconButton(systemName: "magnifyingglass", label: "Chercher l'adresse dans Plans", action: { startSearch() })
                    .disabled(isSearching || PlaceRules.cleanedName(address).isEmpty)
            }
            if isSearching { DOMention(text: "Recherche dans Plans") }
            if let message = searchMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(palette.danger)
            }
            if !hits.isEmpty {
                PLTListGroup {
                    ForEach(hits) { (hit: PlaceAddressHit) in
                        PLTRow(symbol: "mappin", tone: .neutral, title: hit.name, subtitle: hit.detail,
                               showsSeparator: hit.id != hits.last?.id, action: { choose(hit) })
                    }
                }
            }
        }
    }

    private func resetSearch() {
        search?.cancel()
        hits = []
        searchMessage = nil
        isSearching = false
    }

    private func startSearch() {
        let text: String = PlaceRules.cleanedName(address)
        guard !text.isEmpty else { return }
        resetSearch()
        isSearching = true
        let origin: CLLocationCoordinate2D = center
        search = Task { @MainActor in
            let outcome: PlaceAddressOutcome = await PlaceAddressSearch.find(text, near: origin)
            guard !Task.isCancelled else { return }
            isSearching = false
            switch outcome {
            case .found(let list): hits = list
            case .none: searchMessage = "Aucune adresse trouvée."
            case .failed: searchMessage = "Recherche impossible. Vérifie ta connexion."
            }
        }
    }

    private func choose(_ hit: PlaceAddressHit) {
        address = hit.detail ?? hit.name
        foundName = hit.name
        hits = []
        move(to: CLLocationCoordinate2D(latitude: hit.latitude, longitude: hit.longitude))
    }
}

/// Un résultat de recherche d'adresse.
struct PlaceAddressHit: Identifiable {
    let id: UUID = UUID()
    let name: String
    let detail: String?
    let latitude: Double
    let longitude: Double
}

enum PlaceAddressOutcome {
    case found([PlaceAddressHit])
    case none
    case failed
}

/// Recherche d'adresse dans Plans, lancée seulement par l'utilisateur.
@MainActor
enum PlaceAddressSearch {
    static func find(_ text: String, near center: CLLocationCoordinate2D) async -> PlaceAddressOutcome {
        let request: MKLocalSearch.Request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.region = MKCoordinateRegion(center: center, latitudinalMeters: 20_000, longitudinalMeters: 20_000)
        do {
            let response: MKLocalSearch.Response = try await MKLocalSearch(request: request).start()
            let hits: [PlaceAddressHit] = response.mapItems.prefix(5).map { (item: MKMapItem) -> PlaceAddressHit in
                let full: String? = item.placemark.title
                let name: String = item.name ?? full ?? text
                return PlaceAddressHit(name: name, detail: full == name ? nil : full,
                                       latitude: item.placemark.coordinate.latitude, longitude: item.placemark.coordinate.longitude)
            }
            return hits.isEmpty ? .none : .found(hits)
        } catch {
            return (error as? MKError)?.code == .placemarkNotFound ? .none : .failed
        }
    }
}

/// Rayon d'une zone : la valeur et son curseur.
struct PlaceRadiusSlider: View {
    @Environment(\.palette) private var palette
    @Binding var radius: Double
    /// Appelé quand le doigt quitte le curseur.
    let onCommit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text("Rayon")
                    .foregroundStyle(palette.textSecondary)
                Spacer(minLength: Theme.Spacing.s)
                Text("\(Int(radius.rounded())) m")
                    .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
            }
            .accessibilityHidden(true)
            Slider(value: $radius, in: PlaceRules.minRadius...PlaceRules.maxRadius, step: 10) { (editing: Bool) in
                if !editing { onCommit() }
            }
            .tint(palette.accent)
            .frame(minHeight: 44)
            .accessibilityLabel("Rayon")
            .accessibilityValue("\(Int(radius.rounded())) mètres")
        }
    }
}

/// « Touche Supérette » : deux zones se recouvrent.
struct PlaceTouchLabel: View {
    @Environment(\.palette) private var palette
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(palette.warning)
    }
}
