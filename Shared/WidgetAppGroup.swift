import Foundation

/// Dossier partagé entre l'app et l'extension de widgets. Son nom dépend de qui signe l'IPA :
/// - AltStore crée « groupe.TEAMID » et l'écrit dans Info.plist, clé ALTAppGroups, de l'app ET de l'extension ;
/// - un certificat (Ksign, Feather…) impose les groupes de son profil, sous d'autres noms, ou aucun : on les lit dans la signature.
enum WidgetAppGroup {
    static let baseIdentifier: String = "group.io.github.elprofessorfridg.personallifetracker"
    static let altStoreKey: String = "ALTAppGroups"

    /// Pur : groupes à essayer, dans l'ordre. D'abord ceux qui dérivent du nôtre, puis le nom d'origine, puis ceux de la signature.
    static func candidates(info: [String: Any]?, granted: [String] = []) -> [String] {
        let declared: [String] = (info?[altStoreKey] as? [String]) ?? []
        let ours: [String] = declared.filter(isOurs)
        var result: [String] = []
        for name in ours + granted.filter(isOurs) + [baseIdentifier] + granted where !result.contains(name) {
            result.append(name)
        }
        return result
    }

    static func isOurs(_ name: String) -> Bool {
        return name == baseIdentifier || name.hasPrefix(baseIdentifier + ".")
    }

    /// Un dossier qui n'est pas le nôtre peut servir à d'autres apps du même certificat : le fichier y porte notre nom.
    static func fileName(_ item: WidgetChannel.Item, group: String) -> String {
        let name: String = "\(item.rawValue).json"
        return isOurs(group) ? name : "io.github.elprofessorfridg.personallifetracker.\(name)"
    }

    /// Vide si aucun groupe n'est accessible.
    static func fileURLs(_ item: WidgetChannel.Item) -> [URL] {
        return folders.map { $0.url.appendingPathComponent(fileName(item, group: $0.name)) }
    }

    /// Demandé une fois au système : chaque demande prend jusqu'à cent millisecondes, et l'Accueil en a besoin pour s'afficher.
    private static let folders: [(name: String, url: URL)] = names.compactMap { (name: String) -> (name: String, url: URL)? in
        #if canImport(Security)
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name).map { (name: name, url: $0) }
        #else
        return nil
        #endif
    }

    /// Lu une fois : la signature ne change pas tant que l'app tourne.
    private static let names: [String] = candidates(info: Bundle.main.infoDictionary, granted: signedGroups())

    /// La signature de l'exécutable, sinon le profil (celui de l'extension, puis celui de l'app qui la contient).
    private static func signedGroups() -> [String] {
        let bundle: URL = Bundle.main.bundleURL
        if let url = Bundle.main.executableURL, let data = try? Data(contentsOf: url, options: .mappedIfSafe),
           let entitlements = SignedEntitlements.fromExecutable(data) {
            let found: [String] = SignedEntitlements.groups(entitlements)
            if !found.isEmpty { return found }
        }
        for folder in [bundle, bundle.deletingLastPathComponent().deletingLastPathComponent()] {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("embedded.mobileprovision")) else { continue }
            let found: [String] = SignedEntitlements.groups(SignedEntitlements.fromProfile(data))
            if !found.isEmpty { return found }
        }
        return []
    }
}
