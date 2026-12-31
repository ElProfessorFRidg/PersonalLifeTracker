import Foundation

/// Trajet entre le domicile et un lieu, avec le transport choisi pour ce lieu.
struct HomeTrip: Equatable {
    let from: PlaceFact
    let to: PlaceFact
    let mode: TravelMode

    /// Nil sans domicile, ou si le lieu est lui-même le domicile.
    init?(to placeUID: UUID, places: [PlaceFact], settings: TravelSettings) {
        guard let home = places.first(where: { $0.type == .domicile }),
              let target = places.first(where: { $0.id == placeUID }), target.type != .domicile else { return nil }
        from = home
        to = target
        mode = settings.mode(for: placeUID)
    }

    var meters: Double {
        return TravelDepartureRules.straightLineMeters(fromLatitude: from.latitude, fromLongitude: from.longitude,
                                                       toLatitude: to.latitude, toLongitude: to.longitude)
    }
}

/// Durées données par Plans depuis le domicile, par heure d'arrivée. Aucune position dedans :
/// la distance suffit à voir que le domicile ou le lieu a bougé.
struct HomeTravelMemory {
    struct Entry: Codable, Equatable {
        let placeUID: UUID
        let modeRaw: String
        let meters: Int
        let arrival: Date
        let seconds: Int
    }

    static let key: String = "plt.travel.home"
    /// Un ancien trajet sert encore de repère sans réseau, puis il est oublié.
    static let keptSeconds: TimeInterval = 30 * 86_400

    let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
    }

    private var entries: [Entry] {
        guard let data = defaults.data(forKey: HomeTravelMemory.key) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    private func matching(_ trip: HomeTrip) -> [Entry] {
        let meters: Int = Int(trip.meters.rounded())
        return entries.filter { $0.placeUID == trip.to.id && $0.modeRaw == trip.mode.rawValue && $0.meters == meters }
    }

    func remember(seconds: Int, for trip: HomeTrip, arrival: Date, now: Date) {
        var kept: [Entry] = entries.filter { (e: Entry) -> Bool in
            e.arrival > now.addingTimeInterval(-HomeTravelMemory.keptSeconds) && !(e.arrival == arrival && e.placeUID == trip.to.id)
        }
        kept.append(Entry(placeUID: trip.to.id, modeRaw: trip.mode.rawValue, meters: Int(trip.meters.rounded()), arrival: arrival, seconds: seconds))
        guard let data = try? JSONEncoder().encode(kept) else { return }
        defaults.set(data, forKey: HomeTravelMemory.key)
    }

    func knows(_ trip: HomeTrip, arrival: Date) -> Bool {
        return matching(trip).contains { $0.arrival == arrival }
    }

    /// La durée pour cette arrivée, sinon celle de l'heure de la journée la plus proche.
    func seconds(for trip: HomeTrip, arrival: Date, calendar: Calendar) -> Int? {
        let known: [Entry] = matching(trip)
        if let exact = known.first(where: { $0.arrival == arrival }) { return exact.seconds }
        let wanted: Int = SessionDurations.minuteOfDay(arrival, calendar: calendar)
        return known.min { (a: Entry, b: Entry) -> Bool in
            abs(SessionDurations.minuteOfDay(a.arrival, calendar: calendar) - wanted) < abs(SessionDurations.minuteOfDay(b.arrival, calendar: calendar) - wanted)
        }?.seconds
    }
}

/// Temps pour aller d'un domicile à un lieu : ta durée, sinon Plans, sinon le vol d'oiseau, sinon la durée par défaut.
enum HomeTravel {
    static func estimate(to placeUID: UUID, arrival: Date, places: [PlaceFact], settings: TravelSettings,
                         memory: HomeTravelMemory = HomeTravelMemory(), calendar: Calendar = Calendar.current) -> TravelEstimate {
        if let minutes = settings.minutes(for: placeUID) { return TravelEstimate(seconds: minutes * 60, source: .manual) }
        let trip: HomeTrip? = HomeTrip(to: placeUID, places: places, settings: settings)
        return TravelDepartureRules.resolve(mapKitSeconds: trip.flatMap { memory.seconds(for: $0, arrival: arrival, calendar: calendar) },
                                            distanceMeters: trip?.meters, mode: settings.mode(for: placeUID),
                                            fallbackMinutes: settings.fallbackMinutes)
    }

    /// Les trajets à demander à Plans : pas ceux que tu as réglés toi-même, ni ceux déjà connus.
    static func missing(_ arrivals: [(placeUID: UUID, date: Date)], places: [PlaceFact], settings: TravelSettings,
                        memory: HomeTravelMemory = HomeTravelMemory()) -> [(trip: HomeTrip, date: Date)] {
        return arrivals.compactMap { (arrival: (placeUID: UUID, date: Date)) -> (trip: HomeTrip, date: Date)? in
            guard settings.minutes(for: arrival.placeUID) == nil,
                  let trip = HomeTrip(to: arrival.placeUID, places: places, settings: settings),
                  !memory.knows(trip, arrival: arrival.date) else { return nil }
            return (trip, arrival.date)
        }
    }

    /// « 15 min à pied, 10 min de marge »
    static func detail(_ estimate: TravelEstimate, mode: TravelMode, marginMinutes: Int) -> String {
        let trip: String = "\(Formatting.duration(minutes: TravelDepartureRules.minutesCeil(estimate.seconds))) \(mode.phrase)"
        return marginMinutes > 0 ? "\(trip), \(Formatting.duration(minutes: marginMinutes)) de marge" : trip
    }
}
