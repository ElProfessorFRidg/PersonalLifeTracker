import Foundation

/// Lit si un module est activé depuis n'importe où (service, notification), sans vue ni ModuleStore.
enum ModuleFlag {
    static func isEnabled(_ id: String, defaults: UserDefaults = UserDefaults.standard) -> Bool {
        guard ModuleRegistry.definition(for: id)?.isAvailable == true else { return false }
        if let stored = defaults.array(forKey: ModuleStore.defaultsKey) as? [String] {
            return stored.contains(id)
        }
        return ModuleRegistry.defaultEnabledIDs.contains(id)
    }
}

/// Réglages des notifications (section 123). Les valeurs par défaut sont celles de `DetectionNotificationRules`.
struct NotificationPreferences: Codable, Equatable {
    var quietHoursOn: Bool = true
    /// Heure de début du silence, 0 à 23.
    var quietStartHour: Int = DetectionNotificationRules.quietStartHour
    /// Heure de fin du silence, 0 à 23 (exclue).
    var quietEndHour: Int = DetectionNotificationRules.quietEndHour
    var maxPerDay: Int = DetectionNotificationRules.maxPerDay
    /// Types coupés : "arrival", "departure" ou l'identifiant d'un module.
    var mutedTypes: Set<String> = []

    static let standard: NotificationPreferences = NotificationPreferences()

    func allows(_ type: String) -> Bool { return !mutedTypes.contains(type) }

    mutating func setMuted(_ type: String, _ muted: Bool) {
        if muted { mutedTypes.insert(type) } else { mutedTypes.remove(type) }
    }
}

struct NotificationPreferencesStore {
    static let key: String = "plt.notifications.preferences"
    let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
    }

    /// Réglages enregistrés, que le module soit actif ou non (pour l'écran).
    func load() -> NotificationPreferences {
        guard let data = defaults.data(forKey: NotificationPreferencesStore.key),
              let value = try? JSONDecoder().decode(NotificationPreferences.self, from: data) else { return .standard }
        return value
    }

    /// Réglages à appliquer : ceux par défaut si le module smart_notifications est coupé.
    func effective() -> NotificationPreferences {
        return ModuleFlag.isEnabled("smart_notifications", defaults: defaults) ? load() : .standard
    }

    func save(_ value: NotificationPreferences) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: NotificationPreferencesStore.key)
        }
    }
}

/// Période du mode vacances (section 73). `end` nil : jusqu'à nouvel ordre.
struct VacationPause: Codable, Equatable {
    var start: Date
    /// Premier instant après la pause (minuit du jour de reprise).
    var end: Date?

    func contains(_ date: Date) -> Bool {
        if date < start { return false }
        guard let end = end else { return true }
        return date < end
    }

    func isOver(_ date: Date) -> Bool {
        guard let end = end else { return false }
        return date >= end
    }
}

struct VacationPauseStore {
    static let key: String = "plt.vacation_mode.pause"
    let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
    }

    func load() -> VacationPause? {
        guard let data = defaults.data(forKey: VacationPauseStore.key) else { return nil }
        return try? JSONDecoder().decode(VacationPause.self, from: data)
    }

    func save(_ pause: VacationPause?) {
        if let pause = pause, let data = try? JSONEncoder().encode(pause) {
            defaults.set(data, forKey: VacationPauseStore.key)
        } else {
            defaults.removeObject(forKey: VacationPauseStore.key)
        }
    }

    /// Pause à respecter : ignorée si le module est coupé, pour ne jamais bloquer la détection sans écran pour la relancer.
    func activePause() -> VacationPause? {
        return ModuleFlag.isEnabled("vacation_mode", defaults: defaults) ? load() : nil
    }

    func isPaused(now: Date) -> Bool {
        return activePause()?.contains(now) ?? false
    }
}
