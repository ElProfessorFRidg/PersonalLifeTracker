import Foundation
import ActivityKit

/// Une séance de concentration sur l'écran verrouillé.
struct FocusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var start: Date
        var end: Date
    }

    var minutes: Int
    var species: Int
}
