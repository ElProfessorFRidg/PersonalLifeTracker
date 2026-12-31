import Foundation
import Observation

/// Demande à Plans les trajets depuis le domicile qui manquent. Un trajet connu n'est jamais redemandé.
@MainActor
@Observable
final class HomeTravelService {
    static let shared: HomeTravelService = HomeTravelService()
    /// Au plus une semaine de premiers créneaux par passage.
    static let limit: Int = 7

    /// Change quand Plans a répondu : les écrans qui le lisent se redessinent.
    private(set) var updates: Int = 0

    func refresh(_ arrivals: [(placeUID: UUID, date: Date)], places: [PlaceFact], now: Date = Date()) async {
        if UITestLaunch.isOn { return }
        let missing: [(trip: HomeTrip, date: Date)] = HomeTravel.missing(arrivals, places: places, settings: TravelSettingsStore.shared.settings)
        var failed: Set<UUID> = []
        var found: Bool = false
        for item in missing.prefix(HomeTravelService.limit) where !failed.contains(item.trip.to.id) {
            let seconds: Int? = await TravelETAService.expectedTravelSeconds(
                fromLatitude: item.trip.from.latitude, fromLongitude: item.trip.from.longitude,
                toLatitude: item.trip.to.latitude, toLongitude: item.trip.to.longitude, mode: item.trip.mode, arrival: item.date)
            if let seconds, seconds > 0 {
                HomeTravelMemory().remember(seconds: seconds, for: item.trip, arrival: item.date, now: now)
                found = true
            } else {
                failed.insert(item.trip.to.id)
            }
            if Task.isCancelled { break }
        }
        if found { updates += 1 }
    }
}
