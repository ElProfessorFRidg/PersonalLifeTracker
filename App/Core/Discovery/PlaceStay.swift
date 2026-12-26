import Foundation

/// Un endroit où tu restes, suivi par l'app elle-même : iOS livre ses visites avec des heures de retard, ou jamais.
struct PlaceStay: Codable, Equatable {
    var latitude: Double
    var longitude: Double
    var accuracy: Double
    /// Première position lue ici.
    let since: Date
    var lastSeen: Date
    /// Dernière preuve que tu étais ailleurs, juste avant.
    let before: Date?
}

/// Où tu es et depuis quand, position après position.
struct PlaceStayTrack: Codable, Equatable {
    var stay: PlaceStay? = nil
    /// Dernière fois que tu étais en route ou que tu quittais un lieu.
    var awayAt: Date? = nil
}

/// Ce que vaut l'heure d'arrivée.
enum PlaceArrivalClue: Equatable {
    /// Livrée par iOS.
    case exact
    /// Vu ailleurs moins d'une demi-heure avant.
    case about
    /// Tu y étais peut-être déjà.
    case atLeast
}

/// Pur, Foundation seulement.
enum PlaceStayRules {
    /// Une position plus vague ne situe pas un bâtiment, elle dit au mieux que tu n'es plus au même endroit.
    static let maxAccuracy: Double = 300
    static let maxVagueAccuracy: Double = 3000
    static let vagueMargin: Double = 200
    /// Ni à pied, ni un sursaut du GPS.
    static let movingSpeed: Double = 3
    /// Ailleurs juste avant : la première position lue est presque l'heure d'arrivée.
    static let closeCall: TimeInterval = 30 * 60
    /// Sous ce temps, « au moins » n'apprend rien.
    static let minAge: TimeInterval = 5 * 60
    /// Une présence confirmée à l'instant peut remonter à plusieurs jours.
    static let confirmedMaxAge: TimeInterval = 7 * 86_400

    static func isSame(_ stay: PlaceStay, latitude: Double, longitude: Double, accuracy: Double) -> Bool {
        let meters: Double = PlaceDiscoveryRules.distance(stay.latitude, stay.longitude, latitude, longitude)
        return meters <= max(75, stay.accuracy + accuracy)
    }

    static func adding(_ fix: PlaceFix, to track: PlaceStayTrack) -> PlaceStayTrack {
        guard PlaceDiscoveryRules.validFix(latitude: fix.latitude, longitude: fix.longitude, accuracy: 0),
              fix.accuracy >= 0, fix.accuracy <= maxVagueAccuracy, fix.date > (track.stay?.lastSeen ?? .distantPast),
              fix.date >= (track.awayAt ?? .distantPast) else { return track }
        var result: PlaceStayTrack = track
        if fix.accuracy > maxAccuracy {
            guard let stay = track.stay else { return track }
            let meters: Double = PlaceDiscoveryRules.distance(stay.latitude, stay.longitude, fix.latitude, fix.longitude)
            return meters > stay.accuracy + fix.accuracy + vagueMargin ? PlaceStayTrack(stay: nil, awayAt: fix.date) : track
        }
        if var stay = track.stay, isSame(stay, latitude: fix.latitude, longitude: fix.longitude, accuracy: fix.accuracy) {
            stay.lastSeen = fix.date
            if fix.accuracy < stay.accuracy {
                stay.latitude = fix.latitude
                stay.longitude = fix.longitude
                stay.accuracy = fix.accuracy
            }
            result.stay = stay
            return result
        }
        let elsewhere: Date? = [track.stay?.lastSeen, track.awayAt].compactMap { $0 }.max()
        if fix.speed > movingSpeed {
            result.stay = nil
            result.awayAt = fix.date
            return result
        }
        result.awayAt = elsewhere
        result.stay = PlaceStay(latitude: fix.latitude, longitude: fix.longitude, accuracy: fix.accuracy, since: fix.date, lastSeen: fix.date, before: elsewhere)
        return result
    }

    /// Sortie d'un lieu enregistré : tu n'es plus là-bas.
    static func leaving(at date: Date, track: PlaceStayTrack) -> PlaceStayTrack {
        // Une position lue après la sortie sait déjà où tu es.
        if let stay = track.stay, stay.since >= date { return track }
        return PlaceStayTrack(stay: nil, awayAt: max(date, track.awayAt ?? date))
    }

    static func clue(_ stay: PlaceStay) -> PlaceArrivalClue {
        guard let before = stay.before else { return .atLeast }
        return stay.since.timeIntervalSince(before) <= closeCall ? .about : .atLeast
    }

    /// L'arrivée livrée par iOS ne vaut plus rien si tu as bougé depuis.
    static func outdates(_ arrival: Date, track: PlaceStayTrack?) -> Bool {
        let moved: Date? = [track?.awayAt, track?.stay?.before].compactMap { $0 }.max()
        guard let last = moved else { return false }
        return last > arrival.addingTimeInterval(closeCall)
    }

    /// Ce qu'on savait à cette heure-là : partir après ne contredit pas une arrivée d'avant.
    static func known(_ track: PlaceStayTrack, at date: Date) -> PlaceStayTrack {
        var past: PlaceStayTrack = track
        if let away = past.awayAt, away >= date { past.awayAt = nil }
        if let stay = past.stay, stay.since >= date || (stay.before ?? .distantPast) >= date { past.stay = nil }
        return past
    }

    /// Écrire à chaque position userait la batterie pour rien.
    static func isWorthSaving(_ new: PlaceStayTrack, over old: PlaceStayTrack) -> Bool {
        guard let a = new.stay, let b = old.stay, a.since == b.since, new.awayAt == old.awayAt else { return new != old }
        return a.accuracy != b.accuracy || a.lastSeen.timeIntervalSince(b.lastSeen) >= 5 * 60
    }
}
