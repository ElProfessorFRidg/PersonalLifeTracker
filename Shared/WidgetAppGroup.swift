import Foundation

/// Dossier partagé entre l'app et l'extension de widgets.
/// AltStore resigne l'IPA : il lit les groupes dans les entitlements du binaire, crée « groupe.TEAMID » sur le compte Apple de l'utilisateur
/// et écrit la liste réelle dans Info.plist, clé ALTAppGroups, de l'app ET de l'extension. Le nom écrit ici n'est donc que la base.
enum WidgetAppGroup {
    static let baseIdentifier: String = "group.io.github.elprofessorfridg.personallifetracker"
    static let altStoreKey: String = "ALTAppGroups"
    static let snapshotFileName: String = "widget_snapshot.json"

    /// Pur : groupes à essayer, dans l'ordre. D'abord ceux d'AltStore qui dérivent du nôtre, puis le nom d'origine (build signée par Xcode).
    static func candidates(info: [String: Any]?) -> [String] {
        let declared: [String] = (info?[altStoreKey] as? [String]) ?? []
        let ours: [String] = declared.filter { (name: String) -> Bool in
            return name == baseIdentifier || name.hasPrefix(baseIdentifier + ".")
        }
        var result: [String] = []
        for name in ours + [baseIdentifier] where !result.contains(name) {
            result.append(name)
        }
        return result
    }

    /// nil si aucun groupe n'est accessible (entitlement absent) : l'appelant affiche « Ouvre l'app ».
    static func containerURL() -> URL? {
        for name in candidates(info: Bundle.main.infoDictionary) {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name) { return url }
        }
        return nil
    }

    static func snapshotURL() -> URL? {
        return containerURL()?.appendingPathComponent(snapshotFileName)
    }
}
