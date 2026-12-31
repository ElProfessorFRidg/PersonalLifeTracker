import Foundation

/// En vacances ou en déplacement : la location, la plage et le resto ne sont pas des lieux à ranger. Pur, Foundation seulement.
enum PlaceTripRules {
    /// Au-delà, on n'y vit pas et on n'y travaille pas tous les jours.
    static let awayMeters: Double = 60_000
    /// Deux semaines de vacances, voyage compris. Plus long, ou une deuxième fois : l'endroit compte peut-être.
    static let tripDays: Int = 16
    /// Tu as dit « non, j'habite pas ici » : l'app ne redemande pas à chaque bâtiment.
    static let homeRefusalDays: Int = 30

    /// Loin de chez toi, de ton taf et de tes cours. Faux tant qu'aucun des trois n'est enregistré : rien à quoi comparer.
    static func isAway(latitude: Double, longitude: Double, places: [PlaceSnapshot]) -> Bool {
        let anchors: [PlaceSnapshot] = places.filter { (p: PlaceSnapshot) -> Bool in
            return p.type == .domicile || p.type == .taf || p.type == .cours || p.alsoWorksHere
        }
        return !anchors.isEmpty && anchors.allSatisfy { (p: PlaceSnapshot) -> Bool in
            return PlaceDiscoveryRules.distance(latitude, longitude, p.latitude, p.longitude) >= awayMeters
        }
    }

    /// Arrêt d'un seul voyage : loin, et tous les passages tiennent dans la même période.
    static func isTripStop(_ stop: DiscoveredPlace, places: [PlaceSnapshot], now: Date) -> Bool {
        guard isAway(latitude: stop.latitude, longitude: stop.longitude, places: places) else { return false }
        let arrivals: [Date] = PlaceDiscoveryRules.freshArrivals(stop, now: now)
        guard let first = arrivals.min(), let last = arrivals.max() else { return true }
        return last.timeIntervalSince(first) <= Double(tripDays) * 86_400
    }

    /// « Tu habites ici ? » vient d'avoir un non.
    static func refusedHome(_ lessons: [PlaceKindLesson], now: Date) -> Bool {
        return lessons.contains { (l: PlaceKindLesson) -> Bool in
            return l.chosen == nil && l.suggested == PlaceType.domicile.rawValue && now.timeIntervalSince(l.date) < Double(homeRefusalDays) * 86_400
        }
    }
}
