import Foundation
import Observation

/// Le pictogramme de chaque lieu : celui que tu as choisi, et celui que Plans laissait deviner à l'ajout. Rien ne quitte l'iPhone.
@Observable
final class PlaceIconStore {
    static let shared: PlaceIconStore = PlaceIconStore()
    static let chosenKey: String = "plt.places.icons.v1"
    static let seenKey: String = "plt.places.iconsSeen.v1"

    private(set) var chosen: [String: String]
    private var seen: [String: String]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
        chosen = defaults.dictionary(forKey: PlaceIconStore.chosenKey) as? [String: String] ?? [:]
        seen = defaults.dictionary(forKey: PlaceIconStore.seenKey) as? [String: String] ?? [:]
    }

    func icon(uid: UUID, name: String, type: PlaceType) -> PlaceIcon {
        let key: String = uid.uuidString
        return PlaceIcons.icon(chosen: chosen[key], name: name, type: type, seen: seen[key])
    }

    /// Ce que l'app prendrait toute seule.
    func automatic(uid: UUID, name: String, type: PlaceType) -> PlaceIcon {
        return PlaceIcons.icon(chosen: nil, name: name, type: type, seen: seen[uid.uuidString])
    }

    /// nil : l'app choisit toute seule.
    func choose(_ icon: PlaceIcon?, for uid: UUID) {
        chosen[uid.uuidString] = icon?.id
        defaults.set(chosen, forKey: PlaceIconStore.chosenKey)
    }

    /// `poi` : catégorie donnée par Plans quand le lieu a été ajouté.
    func remember(poi: String?, for uid: UUID) {
        guard let icon = PlaceIcons.plans(poi) else { return }
        seen[uid.uuidString] = icon.id
        defaults.set(seen, forKey: PlaceIconStore.seenKey)
    }

    /// Relit la mémoire : une sauvegarde vient d'être remise, ou tout vient d'être effacé.
    func reload() {
        chosen = defaults.dictionary(forKey: PlaceIconStore.chosenKey) as? [String: String] ?? [:]
        seen = defaults.dictionary(forKey: PlaceIconStore.seenKey) as? [String: String] ?? [:]
    }
}
