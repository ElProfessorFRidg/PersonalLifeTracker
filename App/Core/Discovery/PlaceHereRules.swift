import Foundation

/// Une position lue une seule fois.
struct PlaceFix: Equatable {
    let latitude: Double
    let longitude: Double
    let accuracy: Double
    /// En mètres par seconde, négative si iOS ne la connaît pas.
    let speed: Double
    let date: Date
}

/// Une arrivée livrée par iOS, sans départ pour l'instant.
struct PlaceArrival: Equatable {
    let latitude: Double
    let longitude: Double
    let accuracy: Double
    let date: Date
}

/// L'endroit où tu es.
struct PlaceHere: Equatable {
    let latitude: Double
    let longitude: Double
    let accuracy: Double
    /// Heure d'arrivée, si iOS l'a livrée.
    let since: Date?
    /// Position lue à l'instant. Sinon, seule l'arrivée est connue : tu as pu repartir.
    let isSeenNow: Bool
}

/// Ce que l'app sait de l'endroit où tu es.
enum PlaceHereSpot: Equatable {
    case saved
    case ignored
    /// Déjà dans les suggestions : une seule fiche pour les deux.
    case suggested(UUID)
    case new
}

/// L'endroit où tu es, et s'il est déjà connu. Pur, Foundation seulement.
enum PlaceHereRules {
    /// Une position plus vieille ne dit plus où tu es.
    static let maxAge: TimeInterval = 10 * 60
    /// Entre deux ouvertures de l'onglet, on ne redemande pas la position.
    static let refreshAfter: TimeInterval = 2 * 60
    static let arrivalMaxAge: TimeInterval = 86400
    /// À pied, on ne dépasse guère 2 m/s : au-delà, tu es en route.
    static let movingSpeed: Double = 2
    /// Au-delà, la position peut tomber sur le bâtiment d'à côté.
    static let maxAccuracy: Double = 65
    /// Un planning ou des cours commencent souvent quelques minutes après l'arrivée.
    static let earlyArrival: TimeInterval = 15 * 60

    static func here(fix: PlaceFix?, arrival: PlaceArrival?, now: Date) -> PlaceHere? {
        let came: PlaceArrival? = arrival.flatMap { (a: PlaceArrival) -> PlaceArrival? in
            let age: TimeInterval = now.timeIntervalSince(a.date)
            return age >= 0 && age <= arrivalMaxAge ? a : nil
        }
        guard let seen = fix, now.timeIntervalSince(seen.date) <= maxAge,
              PlaceDiscoveryRules.validFix(latitude: seen.latitude, longitude: seen.longitude, accuracy: seen.accuracy) else {
            return came.map { (a: PlaceArrival) -> PlaceHere in
                return PlaceHere(latitude: a.latitude, longitude: a.longitude, accuracy: a.accuracy, since: a.date, isSeenNow: false)
            }
        }
        if seen.speed > movingSpeed { return nil }
        if let a = came {
            let meters: Double = PlaceDiscoveryRules.distance(seen.latitude, seen.longitude, a.latitude, a.longitude)
            if PlaceDiscoveryRules.isSamePlace(distance: meters, accuracy: max(seen.accuracy, a.accuracy)) {
                let isBetter: Bool = a.accuracy <= seen.accuracy
                return PlaceHere(latitude: isBetter ? a.latitude : seen.latitude, longitude: isBetter ? a.longitude : seen.longitude,
                                 accuracy: min(a.accuracy, seen.accuracy), since: a.date, isSeenNow: true)
            }
        }
        guard seen.accuracy <= maxAccuracy else { return nil }
        return PlaceHere(latitude: seen.latitude, longitude: seen.longitude, accuracy: seen.accuracy, since: nil, isSeenNow: true)
    }

    /// Le lieu enregistré où tu es : celui dont la zone te couvre le mieux.
    static func savedPlace(_ here: PlaceHere, places: [PlaceSnapshot]) -> UUID? {
        let margin: Double = min(here.accuracy, PlaceSuggestionMerge.defaultAccuracy)
        let inside: [(id: UUID, edge: Double)] = places.map { (p: PlaceSnapshot) -> (id: UUID, edge: Double) in
            return (id: p.id, edge: meters(here, p.latitude, p.longitude) - p.radius)
        }.filter { $0.edge <= margin }
        return inside.min { $0.edge < $1.edge }?.id
    }

    /// `stops` : tous les arrêts en mémoire, ignorés compris.
    static func spot(_ here: PlaceHere, places: [PlaceSnapshot], suggestions: [DiscoveredPlace], stops: [DiscoveredPlace]) -> PlaceHereSpot {
        if savedPlace(here, places: places) != nil { return .saved }
        // Une zone voisine trop grande pour en ajouter une autre à côté.
        let overlap: PlaceOverlapAssessment = PlaceSuggestionMerge.assess(
            latitude: here.latitude, longitude: here.longitude, radius: PlaceRules.minRadius, leaning: nil,
            accuracy: here.accuracy, places: places)
        if overlap == .covered { return .saved }
        let near: DiscoveredPlace? = nearest(here, in: stops)
        if let stop = near {
            if let known = suggestions.first(where: { (s: DiscoveredPlace) -> Bool in return (s.mergedIDs ?? [s.id]).contains(stop.id) }) {
                return .suggested(known.id)
            }
            if stop.dismissed { return .ignored }
        }
        if let known = nearest(here, in: suggestions) { return .suggested(known.id) }
        return .new
    }

    /// Arrêt au même endroit, le plus proche.
    static func nearest(_ here: PlaceHere, in stops: [DiscoveredPlace]) -> DiscoveredPlace? {
        var best: (stop: DiscoveredPlace, meters: Double)? = nil
        for stop in stops {
            let distance: Double = meters(here, stop.latitude, stop.longitude)
            let accuracy: Double = max(here.accuracy, PlaceSuggestionMerge.accuracy(of: stop))
            guard PlaceDiscoveryRules.isSamePlace(distance: distance, accuracy: accuracy) else { continue }
            if let known = best, known.meters <= distance { continue }
            best = (stop: stop, meters: distance)
        }
        return best?.stop
    }

    private static func meters(_ here: PlaceHere, _ latitude: Double, _ longitude: Double) -> Double {
        return PlaceDiscoveryRules.distance(here.latitude, here.longitude, latitude, longitude)
    }

    /// Ce que l'heure laisse penser : un créneau en cours, des cours, ou la nuit.
    static func guess(schedule: SchedulePlaceContext, now: Date, calendar: Calendar) -> PlaceType? {
        let early: Date = now.addingTimeInterval(earlyArrival)
        if schedule.shifts.contains(where: { (s: SchedulePlaceShift) -> Bool in return s.start <= early && now < s.end }) { return .taf }
        if schedule.classDays.contains(where: { (d: SchedulePlaceClassDay) -> Bool in return d.start <= early && now < d.end }) { return .cours }
        let hour: Int = calendar.component(.hour, from: now)
        return hour >= PlaceIdentityRules.nightStartHour || hour < PlaceIdentityRules.nightEndHour ? .domicile : nil
    }
}
