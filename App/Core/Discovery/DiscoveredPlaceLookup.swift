import MapKit

@MainActor
enum DiscoveredPlaceLookup {
    static func lookup(_ place: DiscoveredPlace, accuracy: Double, identifyVenue: Bool) async -> DiscoveredPlaceContext? {
        let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
        var around: [Found] = []
        if identifyVenue { around = await found(around: location) ?? [] }
        let item: MKMapItem? = nearbyVenue(around, accuracy: accuracy)
        let nearby: [PlaceVenue]? = around.isEmpty ? nil : around.compactMap { venue($0) }
        var address = item.flatMap { formattedAddress($0.placemark) }
        if address == nil && !Task.isCancelled {
            let geocoder = CLGeocoder()
            if let placemarks = try? await geocoder.reverseGeocodeLocation(location) {
                address = placemarks.first.flatMap { formattedAddress($0) }
                return DiscoveredPlaceContext(name: item?.name, address: address, category: category(item),
                                              poi: item?.pointOfInterestCategory?.rawValue, nearby: nearby)
            }
        }
        guard !Task.isCancelled, item != nil || address != nil else { return nil }
        return DiscoveredPlaceContext(name: item?.name, address: address, category: category(item),
                                      poi: item?.pointOfInterestCategory?.rawValue, nearby: nearby)
    }

    /// Ce que Plans connaît autour d'un lieu, le plus proche d'abord. Nil si la recherche a échoué.
    static func venues(latitude: Double, longitude: Double) async -> [PlaceVenue]? {
        return await found(around: CLLocation(latitude: latitude, longitude: longitude))?.compactMap { venue($0) }
    }

    private typealias Found = (item: MKMapItem, meters: Double)

    private static func venue(_ found: Found) -> PlaceVenue? {
        guard let name = found.item.name, !name.isEmpty else { return nil }
        return PlaceVenue(name: name, type: category(found.item), meters: found.meters)
    }

    private static func found(around location: CLLocation) async -> [Found]? {
        let request = MKLocalPointsOfInterestRequest(center: location.coordinate, radius: 100)
        let response: MKLocalSearch.Response
        do { response = try await MKLocalSearch(request: request).start() }
        catch { return (error as? MKError)?.code == .placemarkNotFound ? [] : nil }
        return response.mapItems.compactMap { (item: MKMapItem) -> Found? in
            guard let point = item.placemark.location else { return nil }
            let meters: Double = point.distance(from: location)
            return meters <= PlaceNamingRules.nearMeters ? (item: item, meters: meters) : nil
        }.sorted { $0.meters < $1.meters }
    }

    /// Le commerce ou l'école où tu es, seulement s'il est seul tout près.
    private static func nearbyVenue(_ matches: [Found], accuracy: Double) -> MKMapItem? {
        guard let nearest = matches.first, nearest.item.pointOfInterestCategory != nil,
              nearest.meters <= min(45, max(25, accuracy)) else { return nil }
        if matches.count > 1 && matches[1].meters - nearest.meters < 18 { return nil }
        return nearest.item
    }

    private static func category(_ item: MKMapItem?) -> PlaceType? {
        guard let category = item?.pointOfInterestCategory else { return nil }
        if #available(iOS 18, *) {
            switch category {
            case .brewery, .musicVenue, .theater: return .sortie
            case .stadium, .swimming, .tennis: return .sport
            default: break
            }
        }
        switch category {
        case .fitnessCenter: return .sport
        case .school, .university: return .cours
        case .nightlife, .restaurant, .cafe, .movieTheater, .museum: return .sortie
        case .store, .foodMarket, .pharmacy, .bakery: return .courses
        default: return nil
        }
    }

    private static func formattedAddress(_ placemark: CLPlacemark) -> String? {
        let street = [placemark.subThoroughfare, placemark.thoroughfare].compactMap { $0 }.joined(separator: " ")
        let city = [placemark.postalCode, placemark.locality].compactMap { $0 }.joined(separator: " ")
        let address = [street, city].filter { !$0.isEmpty }.joined(separator: ", ")
        return address.isEmpty ? nil : address
    }
}
