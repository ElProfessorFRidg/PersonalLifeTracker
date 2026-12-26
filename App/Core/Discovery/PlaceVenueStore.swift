import Foundation
import Observation

/// Ce que Plans a répondu autour d'une position, gardé pour ne pas redemander.
private struct PlaceVenueAnswer: Codable {
    let latitude: Double
    let longitude: Double
    let venues: [PlaceVenue]
}

/// Commerces, écoles et entreprises autour de tes lieux, d'après Plans. Rien n'est demandé tout seul : l'écran décide.
@MainActor
@Observable
final class PlaceVenueStore {
    static let shared: PlaceVenueStore = PlaceVenueStore()
    /// Hors des sauvegardes, comme les autres mémoires de passage.
    static let key: String = "plt.discovery.stops.venues.v1"
    private static let sameSpotMeters: Double = 30
    private static let maxAnswers: Int = 40

    private var answers: [PlaceVenueAnswer]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
        answers = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([PlaceVenueAnswer].self, from: $0) } ?? []
    }

    /// nil : jamais cherché ici. Vide : Plans ne connaît rien.
    func venues(latitude: Double, longitude: Double) -> [PlaceVenue]? {
        return answers.last(where: { (a: PlaceVenueAnswer) -> Bool in
            return PlaceDiscoveryRules.distance(a.latitude, a.longitude, latitude, longitude) <= Self.sameSpotMeters
        })?.venues
    }

    /// Faux si la recherche a échoué (pas de réseau).
    func search(latitude: Double, longitude: Double) async -> Bool {
        if venues(latitude: latitude, longitude: longitude) != nil { return true }
        guard let found = await DiscoveredPlaceLookup.venues(latitude: latitude, longitude: longitude), !Task.isCancelled else { return false }
        answers = Array((answers + [PlaceVenueAnswer(latitude: latitude, longitude: longitude, venues: found)]).suffix(Self.maxAnswers))
        if let data = try? JSONEncoder().encode(answers) { defaults.set(data, forKey: Self.key) }
        return true
    }

    func clear() {
        answers = []
        defaults.removeObject(forKey: Self.key)
    }
}
