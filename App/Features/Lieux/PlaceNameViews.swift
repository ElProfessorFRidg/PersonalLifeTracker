import SwiftUI
import SwiftData

/// Noms à toucher : ton employeur, ce que Plans connaît autour, la rue.
struct PlaceNameChips: View {
    let type: PlaceType?
    var current: String = ""
    let address: String
    let latitude: Double
    let longitude: Double
    /// Noms des autres lieux.
    let existing: [String]
    var employer: String?
    /// « Écrire un nom », là où il n'y a pas de champ à côté.
    var onWrite: (() -> Void)?
    let onPick: (String) -> Void

    @AppStorage("plt.discovery.automaticMapsLookup") private var automaticMapsLookup: Bool = false
    @State private var isSearching: Bool = false
    @State private var didFail: Bool = false

    private var venues: [PlaceVenue]? {
        return PlaceVenueStore.shared.venues(latitude: latitude, longitude: longitude)
    }

    /// Un domicile ne prend jamais le nom d'un commerce : rien à demander.
    private var canSearch: Bool { return type != .domicile && venues == nil }

    var body: some View {
        let names: [String] = PlaceNamingRules.suggestions(type: type, current: current, address: address, venues: venues ?? [],
                                                           employer: employer, existing: existing)
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if !names.isEmpty || onWrite != nil || (canSearch && !isSearching) {
                DOFlowLayout {
                    ForEach(names, id: \.self) { (name: String) in
                        DOPill(title: name) { onPick(name) }
                    }
                    if canSearch && !isSearching {
                        DOPill(title: didFail ? "Réessayer dans Plans" : "Chercher dans Plans") { Task { await search() } }
                    }
                    if let onWrite = onWrite {
                        DOPill(title: "Écrire un nom", action: onWrite)
                    }
                }
            }
            if isSearching { DOMention(text: "Recherche dans Plans") }
            if didFail && !isSearching { DOMention(text: "Recherche impossible. Vérifie ta connexion.") }
        }
        // Pendant qu'on déplace la carte, la position change sans arrêt : on attend qu'elle se pose.
        .task(id: String(format: "%.3f %.3f %@", latitude, longitude, type?.rawValue ?? "")) {
            guard automaticMapsLookup, canSearch else { return }
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { await search() }
        }
    }

    private func search() async {
        isSearching = true
        let isDone: Bool = await PlaceVenueStore.shared.search(latitude: latitude, longitude: longitude)
        isSearching = false
        didFail = !isDone && !Task.isCancelled
    }
}

/// Un lieu qui s'appelle « Taf » ou « Cours 2 » : de vrais noms, à un toucher.
struct PlaceNameCard: View {
    let place: Place

    @Environment(\.modelContext) private var context
    @Environment(\.palette) private var palette
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @Query(sort: \Place.name) private var places: [Place]
    @Query private var contracts: [Contract]
    @AppStorage("plt.places.keptNames") private var keptNames: String = ""
    @State private var isWriting: Bool = false

    /// Premier lieu dont le nom ne dit rien, sans ceux que tu veux garder tels quels.
    static func needsName(_ place: Place, kept: String) -> Bool {
        return place.type != .domicile && !kept.contains(place.uid.uuidString) && PlaceNamingRules.isGeneric(place.name, address: place.address)
    }

    var body: some View {
        PLTCard {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                Text("« \(place.name) », c'est où ?")
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button("Garder") { keep() }
                    .accessibilityLabel("Garder le nom \(place.name)")
            }
            if !place.address.isEmpty {
                Text(place.address)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
            }
            PlaceNameChips(type: place.type, current: place.name, address: place.address, latitude: place.latitude, longitude: place.longitude,
                           existing: places.filter { $0.uid != place.uid }.map { $0.name },
                           employer: PlaceEmployer.name(for: place.uid, contracts: contracts), onWrite: { isWriting = true }) { (name: String) in
                PlaceFixActions.rename(place, to: name, context: context, undo: undoCenter)
            }
        }
        .sheet(isPresented: $isWriting) { LieuRenommerView(place: place) }
    }

    private func keep() {
        let before: String = keptNames
        let kept: Binding<String> = $keptNames
        kept.wrappedValue = before.isEmpty ? place.uid.uuidString : before + "," + place.uid.uuidString
        undoCenter?.register(message: "Nom gardé") { kept.wrappedValue = before }
    }
}
