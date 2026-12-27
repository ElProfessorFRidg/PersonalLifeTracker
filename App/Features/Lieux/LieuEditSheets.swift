import SwiftUI
import SwiftData
import MapKit

/// Renommer un lieu.
struct LieuRenommerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \Place.name) private var allPlaces: [Place]
    @Query private var contracts: [Contract]
    @State private var name: String
    private let place: Place

    init(place: Place) {
        self.place = place
        _name = State(initialValue: place.name)
    }

    private var issue: PlaceRules.NameIssue? {
        let others: [String] = allPlaces.filter { $0.uid != place.uid }.map { $0.name }
        return PlaceRules.nameIssue(name, existingNames: others)
    }

    var body: some View {
        PlanningFormSheet(title: "Renommer le lieu", isEnabled: issue == nil, action: { save() }) {
            PLTTextField("Nom du lieu", text: $name)
                .textInputAutocapitalization(.sentences)
                .textFieldStyle(.plt)
                .submitLabel(.done)
            if let issue = issue {
                Text(issue.message)
                    .font(.footnote)
                    .foregroundStyle(palette.danger)
            }
            PlaceNameChips(type: place.type, current: name, address: place.address, latitude: place.latitude, longitude: place.longitude,
                           existing: allPlaces.filter { $0.uid != place.uid }.map { $0.name },
                           employer: PlaceEmployer.name(for: place.uid, contracts: contracts)) { (picked: String) in name = picked }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        guard issue == nil else { return }
        if PlaceRules.cleanedName(name) != place.name { PlaceFixActions.rename(place, to: name, context: context, undo: undoCenter) }
        dismiss()
    }
}

/// Déplacer un lieu : même carte, même adresse et même rayon que « Nouveau lieu ».
struct LieuDeplacerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Environment(GeofenceService.self) private var geofence: GeofenceService?
    @Query(sort: \Place.name) private var allPlaces: [Place]
    @State private var center: CLLocationCoordinate2D
    @State private var radius: Double
    @State private var address: String
    @State private var positionChosen: Bool = true
    private let place: Place

    init(place: Place) {
        self.place = place
        _center = State(initialValue: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude))
        _radius = State(initialValue: PlaceRules.clampRadius(place.radius))
        _address = State(initialValue: place.address)
    }

    var body: some View {
        PlanningFormSheet(title: "Déplacer le lieu", actionTitle: "Enregistrer la position",
                          isEnabled: PlaceRules.isValidCoordinate(latitude: center.latitude, longitude: center.longitude),
                          action: { save() }) {
            PlacePositionEditor(center: $center, radius: $radius, address: $address, positionChosen: $positionChosen,
                                others: allPlaces.filter { $0.uid != place.uid }.map { PlaceMapItem($0) },
                                tone: place.type.tone, startsAtUser: false)
        }
    }

    private func save() {
        let before: PlacePosition = PlacePosition(place)
        let moved: Double = PlaceRules.distanceMeters(latitude1: place.latitude, longitude1: place.longitude,
                                                      latitude2: center.latitude, longitude2: center.longitude)
        let after: PlacePosition = PlacePosition(latitude: center.latitude, longitude: center.longitude, radius: radius,
                                                 address: PlaceViewRules.address(previous: place.address, typed: address, movedMeters: moved))
        let uid: UUID = place.uid
        let ctx: ModelContext = context
        let service: GeofenceService? = geofence
        after.write(to: uid, context: ctx, geofence: service)
        undoCenter?.register(message: "Lieu déplacé : \(place.name)") {
            Task { @MainActor in before.write(to: uid, context: ctx, geofence: service) }
        }
        dismiss()
    }
}

/// Position complète d'un lieu, pour l'enregistrer puis l'annuler.
private struct PlacePosition {
    let latitude: Double
    let longitude: Double
    let radius: Double
    let address: String

    init(latitude: Double, longitude: Double, radius: Double, address: String) {
        self.latitude = latitude
        self.longitude = longitude
        self.radius = radius
        self.address = address
    }

    init(_ place: Place) {
        self.init(latitude: place.latitude, longitude: place.longitude, radius: place.radius, address: place.address)
    }

    @MainActor
    func write(to uid: UUID, context: ModelContext, geofence: GeofenceService?) {
        let all: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
        guard let place = all.first(where: { (p: Place) -> Bool in return p.uid == uid }) else { return }
        // Le lieu a changé de place : les mesures d'avant parlent de l'ancien endroit.
        if PlaceRules.distanceMeters(latitude1: place.latitude, longitude1: place.longitude, latitude2: latitude, longitude2: longitude) > 50 {
            PlaceSampleRecorder.removeSamples(placeUID: uid, in: context)
        }
        place.latitude = latitude
        place.longitude = longitude
        place.radius = PlaceRules.clampRadius(radius)
        place.address = address
        context.saveOrReport()
        geofence?.refreshMonitoredPlaces()
    }
}
