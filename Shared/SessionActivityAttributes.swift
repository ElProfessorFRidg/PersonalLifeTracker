import Foundation
import ActivityKit

/// Attributs de la Live Activity. Le début est dans l'état (et non figé) : l'utilisateur peut corriger son heure d'arrivée.
struct SessionActivityAttributes: ActivityAttributes {
    enum Phase: String, Codable, Hashable {
        case running
        /// Départ détecté par le GPS, pas encore confirmé.
        case toConfirm
        case ended
    }

    struct ContentState: Codable, Hashable {
        var activityRaw: String
        var placeName: String?
        var start: Date
        var plannedEnd: Date?
        var end: Date?
        var phase: Phase

        var activity: ActivityType { return ActivityType(rawValue: activityRaw) ?? .unknown }
    }

    var sessionID: UUID
}
