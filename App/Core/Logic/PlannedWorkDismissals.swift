import Foundation

/// Créneaux pour lesquels « Tu y étais ? » a déjà une réponse, gardés un an : revoir une vieille semaine ne repose pas la question. Même mémoire pour l'écran Planning et la notification.
enum PlannedWorkDismissals {
    static let key: String = "plt.planning.dismissedWorkReviews"
    static let memoryDays: Int = 366

    struct Entry: Codable {
        let date: Date
        let reason: String
    }

    static func id(shift: UUID, start: Date, end: Date) -> String {
        return "\(shift):\(start.timeIntervalSinceReferenceDate):\(end.timeIntervalSinceReferenceDate)"
    }

    static func decode(_ data: Data) -> [String: Entry] {
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }

    /// Mémoire avec cette réponse en plus, nil si elle ne s'écrit pas.
    static func adding(_ id: String, reason: String, to data: Data, now: Date) -> Data? {
        var values: [String: Entry] = decode(data).filter { now.timeIntervalSince($0.value.date) < Double(memoryDays) * 86_400 }
        values[id] = Entry(date: now, reason: reason)
        return try? JSONEncoder().encode(values)
    }

    static func remove(_ id: String, defaults: UserDefaults = UserDefaults.standard) {
        var values: [String: Entry] = decode(defaults.data(forKey: key) ?? Data())
        guard values.removeValue(forKey: id) != nil, let data = try? JSONEncoder().encode(values) else { return }
        defaults.set(data, forKey: key)
    }

    static func add(_ id: String, reason: String, now: Date, defaults: UserDefaults = UserDefaults.standard) {
        let current: Data = defaults.data(forKey: key) ?? Data()
        if let data = adding(id, reason: reason, to: current, now: now) {
            defaults.set(data, forKey: key)
        }
    }
}
