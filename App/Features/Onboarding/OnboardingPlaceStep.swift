import SwiftUI
import SwiftData
import CoreLocation

/// Tes lieux : domicile, taf et cours, chacun sur sa fiche. Rien n'est obligatoire.
struct OnboardingPlacesStep: View {
    @Query(sort: \Place.createdAt) private var places: [Place]
    let onOpen: (OnboardingPlaceSlot) -> Void
    let onContinue: () -> Void

    var body: some View {
        let known: [OnboardingPlaceSlot: Place] = OnboardingPlaces.bySlot(places)
        OnboardingPage(symbol: "mappin.and.ellipse", title: "Tes lieux ?", actionTitle: known.isEmpty ? "Plus tard" : "Continuer",
                       action: onContinue) {
            PLTListGroup {
                ForEach(OnboardingPlaceSlot.allCases) { (slot: OnboardingPlaceSlot) in
                    PLTRow(symbol: slot.type.symbolName, tone: slot.type.tone, title: slot.title,
                           value: value(known[slot], slot: slot), showsChevron: true,
                           showsSeparator: slot != OnboardingPlaceSlot.allCases.last,
                           isValuePlaceholder: known[slot] == nil, action: { onOpen(slot) })
                }
            }
        }
    }

    private func value(_ place: Place?, slot: OnboardingPlaceSlot) -> String {
        guard let place = place else { return "À ajouter" }
        return place.name == slot.title ? "Ajouté" : place.name
    }
}

/// Lieux déjà enregistrés, rangés par question.
enum OnboardingPlaces {
    static func bySlot(_ places: [Place]) -> [OnboardingPlaceSlot: Place] {
        var result: [OnboardingPlaceSlot: Place] = [:]
        for slot in OnboardingPlaceSlot.allCases {
            result[slot] = places.first { (p: Place) -> Bool in return slot.matches(type: p.type, alsoWorksHere: p.alsoWorksHere) }
        }
        return result
    }
}

/// Un des trois lieux : là où tu es, ou une adresse. Un toucher sur un résultat l'enregistre. N'ouvre aucune fenêtre d'iOS.
struct OnboardingPlacePage: View {
    @Environment(\.palette) private var palette
    @Environment(\.modelContext) private var context
    @Environment(GeofenceService.self) private var geofence: GeofenceService?
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \Place.createdAt) private var places: [Place]

    let slot: OnboardingPlaceSlot
    let permissions: PermissionRequester
    let onDone: () -> Void

    /// Recherche en cours, gardée si tu reviens en arrière ou si iOS ferme l'app.
    @AppStorage private var text: String
    @State private var hits: [PlaceAddressHit] = []
    @State private var isSearching: Bool = false
    @State private var isLocating: Bool = false
    @State private var searchFailed: Bool = false
    @State private var message: String? = nil
    @State private var attempt: Int = 0
    @State private var confirmsRemoval: Bool = false
    @FocusState private var isFocused: Bool

    init(slot: OnboardingPlaceSlot, permissions: PermissionRequester, onDone: @escaping () -> Void) {
        self.slot = slot
        self.permissions = permissions
        self.onDone = onDone
        _text = AppStorage(wrappedValue: "", OnboardingPlacePage.draftKey(slot))
    }

    static func draftKey(_ slot: OnboardingPlaceSlot) -> String { return "plt.setup.search." + slot.rawValue }

    private var existing: Place? { return OnboardingPlaces.bySlot(places)[slot] }

    /// Une position approximative se trompe de plusieurs kilomètres : elle ne sert pas à placer un lieu.
    private var canLocate: Bool {
        guard permissions.location == .whenInUse || permissions.location == .always else { return false }
        return CLLocationManager().accuracyAuthorization == .fullAccuracy
    }

    var body: some View {
        let known: Place? = existing
        OnboardingPage(symbol: slot.type.symbolName, title: slot.question, actionTitle: mainTitle(known),
                       isActionEnabled: !isLocating, secondary: secondary(known), action: { act(known) }) {
            field(known)
            results
            if known != nil {
                Button("Retirer ce lieu", role: .destructive) { confirmsRemoval = true }
                    .buttonStyle(.pltText)
                    .disabled(isLocating)
            }
        }
        .task(id: "\(text)|\(attempt)") { await search() }
        .confirmationDialog("Retirer ce lieu ?", isPresented: $confirmsRemoval, titleVisibility: .visible) {
            Button("Retirer", role: .destructive) { remove() }
            Button("Annuler", role: .cancel) {}
        }
    }

    // MARK: Boutons

    private func mainTitle(_ known: Place?) -> String {
        if isLocating { return "Recherche de ta position..." }
        if known != nil { return "Continuer" }
        return canLocate ? "J'y suis en ce moment" : "Plus tard"
    }

    /// Un lieu déjà placé ne bouge qu'avec ce deuxième bouton.
    private func secondary(_ known: Place?) -> OnboardingSecondary? {
        guard known != nil, canLocate else { return nil }
        return OnboardingSecondary(title: "Le placer là où je suis", action: { saveHere() })
    }

    private func act(_ known: Place?) {
        if known == nil && canLocate { saveHere() } else { finish() }
    }

    // MARK: Adresse

    /// Le lieu déjà connu s'affiche en grisé.
    private func field(_ known: Place?) -> some View {
        PLTTextField(known.map { $0.address.isEmpty ? $0.name : $0.address } ?? "Adresse ou nom du lieu", text: $text)
            .focused($isFocused)
            .textContentType(.fullStreetAddress)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .onSubmit { attempt += 1 }
            .textFieldStyle(.plt)
            .accessibilityLabel("Adresse ou nom du lieu")
    }

    @ViewBuilder
    private var results: some View {
        if isSearching { DOMention(text: "Recherche dans Plans") }
        if let message = message {
            PLTBanner(kind: .error, title: message, actionTitle: searchFailed ? "Réessayer" : nil,
                      action: searchFailed ? { attempt += 1 } : nil)
        }
        if !hits.isEmpty {
            PLTListGroup {
                ForEach(hits) { (hit: PlaceAddressHit) in
                    PLTRow(symbol: "mappin", tone: .neutral, title: hit.name, subtitle: hit.detail,
                           showsSeparator: hit.id != hits.last?.id, action: { choose(hit) })
                }
            }
            .disabled(isLocating)
        }
    }

    // MARK: Recherche

    /// Attend une demi-seconde sans frappe. Une nouvelle frappe annule la recherche d'avant.
    private func search() async {
        hits = []
        message = nil
        searchFailed = false
        isSearching = false
        let query: String = PlaceRules.cleanedName(text)
        guard query.count >= 3 else { return }
        try? await Task.sleep(nanoseconds: 500_000_000)
        if Task.isCancelled { return }
        isSearching = true
        let outcome: PlaceAddressOutcome = await PlaceAddressSearch.find(query, near: searchCenter)
        if Task.isCancelled { return }
        isSearching = false
        switch outcome {
        case .found(let list): hits = list
        case .none: message = "Aucune adresse trouvée."
        case .failed:
            searchFailed = true
            message = "Recherche impossible. Vérifie ta connexion."
        }
    }

    /// Près de toi si la position est déjà permise, sinon près d'un lieu connu.
    private var searchCenter: CLLocationCoordinate2D {
        if let here = CLLocationManager().location { return here.coordinate }
        if let near = places.first { return CLLocationCoordinate2D(latitude: near.latitude, longitude: near.longitude) }
        return CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
    }

    // MARK: Enregistrer

    private func choose(_ hit: PlaceAddressHit) {
        let address: String = hit.detail ?? hit.name
        let name: String = OnboardingFlow.placeName(slot, found: hit.name, address: address, current: existing?.name,
                                                    existingNames: otherNames)
        save(name: name, latitude: hit.latitude, longitude: hit.longitude, address: address)
    }

    private func saveHere() {
        if isLocating { return }
        isFocused = false
        message = nil
        searchFailed = false
        isLocating = true
        Task { @MainActor in
            let here: PermissionCoordinate? = await permissions.currentCoordinate()
            isLocating = false
            guard let here = here else {
                message = "Position introuvable. Cherche l'adresse."
                return
            }
            let zones: [PlaceRules.Zone] = others.map { PlaceMapItem($0).zone }
            if let taken = OnboardingFlow.placeAlreadyThere(latitude: here.latitude, longitude: here.longitude, among: zones) {
                message = "Ici, c'est déjà « \(taken) ». Cherche l'adresse."
                return
            }
            let name: String = OnboardingFlow.placeName(slot, found: nil, address: nil, current: existing?.name, existingNames: otherNames)
            save(name: name, latitude: here.latitude, longitude: here.longitude, address: "")
        }
    }

    private var others: [Place] {
        let uid: UUID? = existing?.uid
        return places.filter { (p: Place) -> Bool in return p.uid != uid }
    }

    private var otherNames: [String] { return others.map { (p: Place) -> String in return p.name } }

    private func save(name: String, latitude: Double, longitude: Double, address: String) {
        guard PlaceRules.isValidCoordinate(latitude: latitude, longitude: longitude) else {
            message = "Position introuvable. Cherche l'adresse."
            return
        }
        if let known = existing {
            known.name = name
            known.latitude = latitude
            known.longitude = longitude
            known.address = address
        } else {
            context.insert(Place(name: name, type: slot.type, latitude: latitude, longitude: longitude,
                                 radius: PlaceRules.defaultRadius, address: address))
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            message = "Lieu pas enregistré. Réessaie."
            return
        }
        geofence?.refreshMonitoredPlaces()
        text = ""
        finish()
    }

    private func remove() {
        guard let known = existing else { return }
        let copy: ExportedPlace = UndoSnapshots.exportedPlace(known)
        let sessions: [ExportedSession] = known.sessions.map { UndoSnapshots.exportedSession($0) }
        let store: ModelContext = context
        let service: GeofenceService? = geofence
        context.delete(known)
        guard context.saveOrReport() else { return }
        service?.refreshMonitoredPlaces()
        undoCenter?.register(message: "Lieu supprimé : \(copy.name)") {
            try? UndoSnapshots.restorePlace(copy, sessions: sessions, context: store)
            service?.refreshMonitoredPlaces()
        }
        finish()
    }

    private func finish() {
        isFocused = false
        onDone()
    }
}
