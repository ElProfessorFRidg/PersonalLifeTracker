import Foundation
import Observation

/// Réglages du module Pauses (UserDefaults).
@Observable
final class BreakSettingsStore {
    static let shared: BreakSettingsStore = BreakSettingsStore()

    private static let modeKey: String = "plt.breaks.mode"
    private static let paidKey: String = "plt.breaks.paid"
    private static let hoursKey: String = "plt.breaks.reminderHours"
    private static let remindedKey: String = "plt.breaks.remindedSessions"

    /// Aucune, info ou rappel. Défaut : aucune (les pauses ne sont jamais imposées, spec 32).
    private(set) var mode: BreakMode
    /// Pause payée : vrai = rien n'est déduit du temps de travail. Défaut : non payée (mon choix).
    private(set) var isPaid: Bool
    private(set) var reminderHours: Double

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
        self.mode = BreakMode.none
        self.isPaid = false
        self.reminderHours = BreaksRules.defaultReminderHours
        reload()
    }

    /// Relit les réglages : une sauvegarde restaurée ou « Tout supprimer » vient de les changer.
    func reload() {
        let rawMode: String = defaults.string(forKey: BreakSettingsStore.modeKey) ?? BreakMode.none.rawValue
        self.mode = BreakMode(rawValue: rawMode) ?? BreakMode.none
        self.isPaid = defaults.bool(forKey: BreakSettingsStore.paidKey)
        let storedHours: Double = defaults.double(forKey: BreakSettingsStore.hoursKey)
        self.reminderHours = storedHours > 0 ? storedHours : BreaksRules.defaultReminderHours
    }

    func setMode(_ newValue: BreakMode) {
        mode = newValue
        defaults.set(newValue.rawValue, forKey: BreakSettingsStore.modeKey)
    }

    func setPaid(_ newValue: Bool) {
        isPaid = newValue
        defaults.set(newValue, forKey: BreakSettingsStore.paidKey)
    }

    func setReminderHours(_ newValue: Double) {
        let clamped: Double = min(max(newValue, BreaksRules.minReminderHours), BreaksRules.maxReminderHours)
        reminderHours = clamped
        defaults.set(clamped, forKey: BreakSettingsStore.hoursKey)
    }

    /// Sessions déjà rappelées (un seul rappel par session).
    func hasReminded(sessionUID: UUID) -> Bool {
        let list: [String] = defaults.stringArray(forKey: BreakSettingsStore.remindedKey) ?? []
        return list.contains(sessionUID.uuidString)
    }

    func markReminded(sessionUID: UUID) {
        var list: [String] = defaults.stringArray(forKey: BreakSettingsStore.remindedKey) ?? []
        if list.contains(sessionUID.uuidString) { return }
        list.append(sessionUID.uuidString)
        if list.count > 50 { list = Array(list.suffix(50)) }
        defaults.set(list, forKey: BreakSettingsStore.remindedKey)
    }
}

/// Réglage de trajet propre à un lieu.
struct PlaceTravelSetting: Codable, Equatable {
    var modeRaw: String
    var notify: Bool
    /// Durée depuis le domicile réglée à la main. Nil : calculée.
    var minutes: Int? = nil
}

/// Réglages du module Trajet (section 35).
struct TravelSettings: Codable, Equatable {
    var defaultModeRaw: String = TravelMode.walking.rawValue
    var marginMinutes: Int = TravelDepartureRules.defaultMarginMinutes
    var windowMinutes: Int = TravelDepartureRules.defaultWindowMinutes
    var fallbackMinutes: Int = TravelDepartureRules.defaultFallbackTravelMinutes
    /// Notification activée par défaut pour les lieux sans réglage propre. Défaut : non.
    var notifyByDefault: Bool = false
    /// Réglages par lieu, clé = `Place.uid.uuidString`.
    var places: [String: PlaceTravelSetting] = [:]

    var defaultMode: TravelMode {
        return TravelMode(rawValue: defaultModeRaw) ?? TravelMode.walking
    }

    func mode(for placeUID: UUID) -> TravelMode {
        if let s = places[placeUID.uuidString], let m = TravelMode(rawValue: s.modeRaw) { return m }
        return defaultMode
    }

    func notifies(for placeUID: UUID) -> Bool {
        if let s = places[placeUID.uuidString] { return s.notify }
        return notifyByDefault
    }

    func minutes(for placeUID: UUID) -> Int? {
        return places[placeUID.uuidString]?.minutes
    }

    /// Un autre transport : la durée réglée pour l'ancien ne vaut plus.
    mutating func setMode(_ mode: TravelMode, for placeUID: UUID) {
        let current: Bool = notifies(for: placeUID)
        places[placeUID.uuidString] = PlaceTravelSetting(modeRaw: mode.rawValue, notify: current)
    }

    mutating func setNotify(_ notify: Bool, for placeUID: UUID) {
        let current: TravelMode = mode(for: placeUID)
        places[placeUID.uuidString] = PlaceTravelSetting(modeRaw: current.rawValue, notify: notify, minutes: minutes(for: placeUID))
    }

    /// Deux lieux n'en font plus qu'un : le réglage de celui qui part vaut pour celui qui reste, s'il n'en a pas.
    mutating func merge(_ removed: [UUID], into keeper: UUID) {
        let old: [PlaceTravelSetting] = removed.compactMap { places.removeValue(forKey: $0.uuidString) }
        if places[keeper.uuidString] == nil { places[keeper.uuidString] = old.first }
    }

    /// Nil : la durée redevient calculée.
    mutating func setMinutes(_ minutes: Int?, for placeUID: UUID) {
        places[placeUID.uuidString] = PlaceTravelSetting(modeRaw: mode(for: placeUID).rawValue, notify: notifies(for: placeUID), minutes: minutes)
    }
}

@Observable
final class TravelSettingsStore {
    static let shared: TravelSettingsStore = TravelSettingsStore()
    private static let key: String = "plt.travel.settings"

    private(set) var settings: TravelSettings

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
        self.settings = TravelSettings()
        reload()
    }

    func reload() {
        settings = defaults.data(forKey: TravelSettingsStore.key).flatMap { try? JSONRepair.read(TravelSettings.self, from: $0, defaultValue: TravelSettings()) } ?? TravelSettings()
    }

    /// Modifie les réglages puis les enregistre.
    func update(_ change: (inout TravelSettings) -> Void) {
        var copy: TravelSettings = settings
        change(&copy)
        settings = copy
        if let data = try? JSONEncoder().encode(copy) {
            defaults.set(data, forKey: TravelSettingsStore.key)
        }
    }
}
