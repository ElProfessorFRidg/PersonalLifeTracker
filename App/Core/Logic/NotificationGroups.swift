import Foundation

/// Les notifications rangées par thème, comme les fonctions. Pur.
enum NotificationGroups {
    struct Group: Identifiable, Equatable {
        let theme: String
        let types: [String]
        var id: String { return theme }

        /// Vrai si au moins une sonne encore : le bouton du thème coupe tout, sinon il remet tout.
        func isRinging(muted: Set<String>) -> Bool { return types.contains { !muted.contains($0) } }
    }

    static let detection: Set<String> = ["arrival", "departure"]

    /// `title` : le nom lu à l'écran, pour ranger chaque thème par ordre alphabétique. Arrivées et départs en premier.
    static func make(_ types: [String], title: (String) -> String) -> [Group] {
        var byTheme: [String: [String]] = [:]
        for type in types {
            byTheme[detection.contains(type) ? "Lieux et détection" : ModuleCatalog.theme(for: type), default: []].append(type)
        }
        let order: [String] = ["Lieux et détection"] + ModuleCatalog.themeOrder.filter { $0 != "Lieux et détection" }
        return order.compactMap { (theme: String) -> Group? in
            guard let list = byTheme[theme], !list.isEmpty else { return nil }
            let sorted: [String] = list.sorted { (a: String, b: String) -> Bool in
                if detection.contains(a) != detection.contains(b) { return detection.contains(a) }
                return ModuleCatalog.normalize(title(a)) < ModuleCatalog.normalize(title(b))
            }
            return Group(theme: theme, types: sorted)
        }
    }
}
