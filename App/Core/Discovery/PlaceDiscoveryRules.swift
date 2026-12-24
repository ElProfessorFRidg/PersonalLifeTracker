import Foundation

struct PlaceVisitObservation: Codable, Hashable {
    let arrival: Date
    let departure: Date
    let accuracy: Double

    var duration: TimeInterval { departure.timeIntervalSince(arrival) }
}

struct DiscoveredPlaceContext: Codable, Hashable {
    let name: String?
    let address: String?
    let category: PlaceType?
    /// Catégorie Plans brute (MKPointOfInterestCategory.rawValue), absente des anciens contextes.
    var poi: String? = nil
    /// Tout ce que Plans connaît autour, pour nommer le lieu selon son type.
    var nearby: [PlaceVenue]? = nil
}

struct DiscoveredPlace: Codable, Identifiable, Hashable {
    var id = UUID()
    var latitude: Double
    var longitude: Double
    var arrivals: [Date] = []
    var dismissed = false
    // Optional fields preserve the existing on-device discovery history.
    var visits: [PlaceVisitObservation]?
    var context: DiscoveredPlaceContext?
    /// Renseigné seulement sur une suggestion regroupée (jamais lu pour un arrêt stocké) : identifiants des arrêts réunis.
    var mergedIDs: [UUID]?
}

struct PlaceRecommendation: Equatable {
    let type: PlaceType
    let reason: String
}

struct PendingPlaceVisit: Codable {
    let latitude: Double
    let longitude: Double
    let arrival: Date
    let accuracy: Double
}

enum PlaceDiscoveryRules {
    static let history: TimeInterval = 45 * 86400
    static let minimumStay: TimeInterval = 600
    /// Sortie de 30 minutes au plus : on n'a pas quitté le lieu, le séjour continue.
    static let shortOuting: TimeInterval = 30 * 60
    /// Deux fiches à moins de 60 m sont le même bâtiment : un relevé entre les deux n'est pas ambigu.
    private static let sameBuildingDistance = 60.0
    private static let maximumAccuracy = 100.0

    static func distance(_ lat: Double, _ lon: Double, _ otherLat: Double, _ otherLon: Double) -> Double {
        PlaceRules.distanceMeters(latitude1: lat, longitude1: lon, latitude2: otherLat, longitude2: otherLon)
    }

    static func validFix(latitude: Double, longitude: Double, accuracy: Double) -> Bool {
        latitude.isFinite && longitude.isFinite && abs(latitude) <= 90 && abs(longitude) <= 180
            && accuracy.isFinite && accuracy >= 0 && accuracy <= maximumAccuracy
    }

    static func isSamePlace(distance: Double, accuracy: Double) -> Bool {
        distance <= min(75, max(35, accuracy))
    }

    static func freshArrivals(_ candidate: DiscoveredPlace, now: Date) -> [Date] {
        candidate.arrivals.filter { $0 >= now.addingTimeInterval(-history) && $0 <= now }
    }

    static func observations(_ candidate: DiscoveredPlace, now: Date) -> [PlaceVisitObservation] {
        (candidate.visits ?? []).filter { $0.arrival >= now.addingTimeInterval(-history) && $0.departure <= now }
    }

    static func acceptsSuggestion(_ candidate: DiscoveredPlace, now: Date, calendar: Calendar) -> Bool {
        let arrivals = freshArrivals(candidate, now: now)
        let distinctDays = Set(arrivals.map { calendar.startOfDay(for: $0) })
        if distinctDays.count >= 2 { return true }
        return observations(candidate, now: now).contains {
            $0.duration >= 20 * 60 && $0.accuracy <= 65 && $0.departure >= now.addingTimeInterval(-14 * 86400)
        }
    }

    static func recommendation(_ candidate: DiscoveredPlace, now: Date, calendar: Calendar) -> PlaceRecommendation? {
        let visits = observations(candidate, now: now)
        let longVisits = visits.filter { $0.duration >= 2 * 3600 }
        let longDays = Set(longVisits.map { calendar.startOfDay(for: $0.arrival) })
        let nights = Set(visits.compactMap { overnightDay(for: $0, calendar: calendar) })
        if candidate.context?.category == nil, nights.count >= 3, nights.count * 2 >= longVisits.count {
            return PlaceRecommendation(type: .domicile, reason: "Plusieurs longues visites couvrent le milieu de la nuit.")
        }
        if let category = candidate.context?.category, category != .courses {
            return PlaceRecommendation(type: category, reason: "Catégorie du lieu proche dans Apple Plans.")
        }
        if longDays.count >= 3 {
            return PlaceRecommendation(type: .taf, reason: "Tu as passé au moins deux heures ici sur trois jours différents.")
        }
        // Older versions only kept arrival timestamps for completed stops.
        // Treat them as recurring visits, without assuming how long they lasted.
        let timedArrivals = Set(visits.map(\.arrival))
        let legacyDays = Set(freshArrivals(candidate, now: now).compactMap { arrival -> Date? in
            let hour = calendar.component(.hour, from: arrival)
            guard !timedArrivals.contains(arrival), (5..<19).contains(hour) else { return nil }
            return calendar.startOfDay(for: arrival)
        })
        if nights.isEmpty, longDays.union(legacyDays).count >= 3 {
            return PlaceRecommendation(type: .taf, reason: "Tu es passé ici sur au moins trois jours. Certains anciens passages n’ont pas d’heure de départ.")
        }
        if candidate.context?.category == .courses {
            return PlaceRecommendation(type: .courses, reason: "Commerce proche indiqué par Apple Plans.")
        }
        return nil
    }

    static func overnightDay(for visit: PlaceVisitObservation, calendar: Calendar) -> Date? {
        return PlaceIdentityRules.nights([visit], calendar: calendar).min()
    }

    static func record(in candidates: inout [DiscoveredPlace], latitude: Double, longitude: Double,
                       accuracy: Double, arrival: Date, departure: Date, now: Date) {
        let cutoff = now.addingTimeInterval(-history)
        guard validFix(latitude: latitude, longitude: longitude, accuracy: accuracy),
              arrival >= cutoff, departure <= now, departure.timeIntervalSince(arrival) >= minimumStay else { return }
        let matches = candidates.indices.compactMap { index -> (Int, Double)? in
            let candidate = candidates[index]
            let meters = distance(latitude, longitude, candidate.latitude, candidate.longitude)
            let candidateAccuracy = candidate.visits?.map(\.accuracy).min() ?? 35
            // One precise visit and one noisier fix can still describe the same stop.
            // Keep separate, nearby buildings when both fixes are precise.
            let matchingRadius = min(85, max(35, hypot(accuracy, candidateAccuracy)))
            let active = candidate.dismissed || candidate.arrivals.contains { $0 >= cutoff }
            return active && meters <= matchingRadius ? (index, meters) : nil
        }.sorted { $0.1 < $1.1 }
        let observation = PlaceVisitObservation(arrival: arrival, departure: departure, accuracy: accuracy)
        if var (index, meters) = matches.first {
            if matches.count > 1 && matches[1].1 - meters < 15 {
                let a = candidates[index], b = candidates[matches[1].0]
                guard distance(a.latitude, a.longitude, b.latitude, b.longitude) <= sameBuildingDistance else { return }
                // La fiche la plus fréquentée gagne ; le regroupement réunit déjà les deux à l'écran.
                if b.arrivals.count > a.arrivals.count { index = matches[1].0 }
            }
            guard !candidates[index].dismissed else { return }
            update(&candidates[index], observation: observation, cutoff: cutoff)
        } else {
            candidates.removeAll { !$0.dismissed && !$0.arrivals.contains { $0 >= cutoff } }
            if candidates.lazy.filter({ !$0.dismissed }).count >= 150 {
                guard let oldest = candidates.indices.filter({ !candidates[$0].dismissed }).min(by: {
                    (candidates[$0].arrivals.max() ?? .distantPast) < (candidates[$1].arrivals.max() ?? .distantPast)
                }) else { return }
                candidates.remove(at: oldest)
            }
            candidates.append(DiscoveredPlace(latitude: latitude, longitude: longitude,
                                              arrivals: [arrival], visits: [observation]))
        }
    }

    private static func update(_ candidate: inout DiscoveredPlace, observation: PlaceVisitObservation, cutoff: Date) {
        var visits = (candidate.visits ?? []).filter { $0.arrival >= cutoff }
        candidate.arrivals.removeAll { $0 < cutoff }
        // Même passage relivré, morceaux qui se recouvrent, ou retour après une petite sortie : un seul séjour.
        let joined = visits.filter {
            abs($0.arrival.timeIntervalSince(observation.arrival)) < 10 * 60
                || ($0.arrival <= observation.departure.addingTimeInterval(shortOuting)
                    && observation.arrival <= $0.departure.addingTimeInterval(shortOuting))
        }
        if let earliest = joined.map(\.arrival).min() {
            // Quelques minutes d'écart à l'arrivée : la même arrivée, on garde celle déjà notée.
            let arrival = earliest.timeIntervalSince(observation.arrival) < 10 * 60 ? earliest : observation.arrival
            let stay = PlaceVisitObservation(
                arrival: arrival,
                departure: joined.map(\.departure).reduce(observation.departure) { max($0, $1) },
                accuracy: joined.map(\.accuracy).reduce(observation.accuracy) { min($0, $1) })
            let absorbed = Set(joined.map(\.arrival))
            visits.removeAll { absorbed.contains($0.arrival) }
            visits.append(stay)
            let counted = candidate.arrivals.contains { absorbed.contains($0) }
            candidate.arrivals.removeAll { absorbed.contains($0) }
            if counted || !hasArrival(candidate, near: stay.arrival) { candidate.arrivals.append(stay.arrival) }
        } else if let legacyIndex = candidate.arrivals.firstIndex(where: { arrival in
            abs(arrival.timeIntervalSince(observation.arrival)) < 10 * 60
                && !visits.contains { $0.arrival == arrival }
        }) {
            // A replay with a departure can complete an arrival recorded by the old app.
            candidate.arrivals[legacyIndex] = observation.arrival
            visits.append(observation)
        } else {
            // Une ancienne arrivée sans départ, moins de 2 h avant ou après : sans doute le même séjour.
            guard !candidate.arrivals.contains(where: { arrival in
                abs(arrival.timeIntervalSince(observation.arrival)) < 2 * 3600
                    && !visits.contains { $0.arrival == arrival }
            }) else { return }
            // Revenu plus tard dans les deux heures : la durée compte, pas un passage de plus.
            if !hasArrival(candidate, near: observation.arrival) { candidate.arrivals.append(observation.arrival) }
            visits.append(observation)
        }
        candidate.arrivals = Array(candidate.arrivals.sorted().suffix(60))
        candidate.visits = Array(visits.sorted { $0.arrival < $1.arrival }.suffix(60))
    }

    private static func hasArrival(_ candidate: DiscoveredPlace, near date: Date) -> Bool {
        candidate.arrivals.contains { abs($0.timeIntervalSince(date)) < 2 * 3600 }
    }
}
