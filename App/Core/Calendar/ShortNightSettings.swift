import Foundation

/// Réglages de l'alerte nuit courte (UserDefaults).
struct ShortNightSettings {
    static let thresholdKey: String = "plt.shortnight.thresholdMinutes"
    static let notifyKey: String = "plt.shortnight.notify"

    let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
    }

    var thresholdMinutes: Int {
        get {
            let stored: Int = defaults.integer(forKey: ShortNightSettings.thresholdKey)
            if stored == 0 { return ShortNightRules.defaultThresholdMinutes }
            return max(ShortNightRules.minThresholdMinutes, min(ShortNightRules.maxThresholdMinutes, stored))
        }
        nonmutating set {
            defaults.set(newValue, forKey: ShortNightSettings.thresholdKey)
        }
    }

    /// Notification la veille, activée par défaut (désactivable).
    var notifyEnabled: Bool {
        get {
            if defaults.object(forKey: ShortNightSettings.notifyKey) == nil { return true }
            return defaults.bool(forKey: ShortNightSettings.notifyKey)
        }
        nonmutating set {
            defaults.set(newValue, forKey: ShortNightSettings.notifyKey)
        }
    }
}
