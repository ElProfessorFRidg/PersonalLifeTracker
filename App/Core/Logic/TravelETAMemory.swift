import Foundation

/// Trajets calculés depuis la vraie position, par créneau, lieu et transport, gardés jusqu'au début du créneau.
/// Sans cette mémoire, la reprogrammation des rappels reviendrait à l'estimation à vol d'oiseau.
struct TravelETAMemory {
    struct Entry: Codable, Equatable {
        let start: Date
        let placeUID: UUID
        let modeRaw: String
        let seconds: Int
    }

    static let key: String = "plt.travel.eta"

    let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
    }

    private var entries: [Entry] {
        guard let data = defaults.data(forKey: TravelETAMemory.key) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    /// Remplace l'ancienne durée du créneau et oublie les créneaux commencés.
    func remember(seconds: Int, for shift: TravelShift, mode: TravelMode, now: Date) {
        var kept: [Entry] = entries.filter { (e: Entry) -> Bool in e.start > now && !(e.start == shift.start && e.placeUID == shift.placeUID) }
        kept.append(Entry(start: shift.start, placeUID: shift.placeUID, modeRaw: mode.rawValue, seconds: seconds))
        guard let data = try? JSONEncoder().encode(kept) else { return }
        defaults.set(data, forKey: TravelETAMemory.key)
    }

    /// Durées encore valables, par début de créneau. Un transport changé depuis rend la durée fausse : elle est ignorée.
    func known(for shifts: [TravelShift], mode: (UUID) -> TravelMode) -> [Date: Int] {
        let all: [Entry] = entries
        var result: [Date: Int] = [:]
        for shift in shifts {
            let wanted: String = mode(shift.placeUID).rawValue
            let match: Entry? = all.first { (e: Entry) -> Bool in
                e.start == shift.start && e.placeUID == shift.placeUID && e.modeRaw == wanted
            }
            if let entry = match { result[shift.start] = entry.seconds }
        }
        return result
    }
}
