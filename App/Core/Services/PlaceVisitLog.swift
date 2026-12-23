import Foundation

/// Passages mesurés dans tes lieux enregistrés, lus une seule fois. Rien ne quitte l'iPhone.
struct PlaceVisitLog {
    /// Même mémoire que `PlaceDiscovery`.
    private static let key: String = "plt.discovery.stops.known.v1"
    private let history: PlaceIdentityHistory

    init(defaults: UserDefaults = UserDefaults.standard) {
        let data: Data? = defaults.data(forKey: PlaceVisitLog.key)
        history = data.flatMap { try? JSONDecoder().decode(PlaceIdentityHistory.self, from: $0) } ?? PlaceIdentityHistory()
    }

    func visits(_ placeID: UUID) -> [PlaceVisitObservation] {
        return history.observations(placeID)
    }
}
