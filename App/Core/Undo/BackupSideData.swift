import Foundation

/// Ce qui n'est pas dans la base : fichiers JSON des modules (Application Support) et réglages (UserDefaults).
enum BackupSideData {
    /// Au-delà, un fichier est ignoré (une sauvegarde doit rester légère).
    static let maxFileBytes: Int = 5_000_000

    /// Jamais sauvegardé : état du téléphone, verrouillage (on ne doit pas se retrouver enfermé), dossier choisi, mémoires de passage.
    static let excludedPrefixes: [String] = [
        "plt.recovery.", "plt.clock.", "plt.geofence.", "plt.notifications.", "plt.setup.", "plt.nudges.", "plt.lastStart.",
        "plt.discovery.stops", "plt.discovery.pending", "plt.pendingCorrection", "plt.folder_backup.", "plt.biometric_lock.",
        "plt.privacy_shield.", "plt.settings.onboardingDone", "plt.modules.seen", "plt.breaks.reminded"
    ]

    static func defaultDirectory() -> URL {
        return JSONFileStore<Int>.defaultDirectory()
    }

    static func isSaved(key: String) -> Bool {
        return key.hasPrefix("plt.") && !excludedPrefixes.contains(where: { key.hasPrefix($0) })
    }

    /// Un nom simple finissant par .json, sans chemin : un fichier importé ne doit jamais écrire ailleurs.
    static func isSafe(fileName: String) -> Bool {
        return fileName.hasSuffix(".json") && !fileName.hasPrefix(".") && !fileName.contains("/") && !fileName.contains("\\")
            && fileName.count <= 80
    }

    /// Remplace les identifiants qui ont changé, dans un texte, une liste, un réglage enregistré en JSON ou la clé d'un réglage.
    static func renamed(_ value: Any, _ map: [String: String]) -> Any {
        if map.isEmpty { return value }
        if let text = value as? String { return renamed(text, map) }
        if let list = value as? [Any] { return list.map { renamed($0, map) } }
        if let table = value as? [String: Any] {
            var result: [String: Any] = [:]
            for (key, one) in table { result[renamed(key, map)] = renamed(one, map) }
            return result
        }
        if let data = value as? Data, let text = String(data: data, encoding: .utf8) { return Data(renamed(text, map).utf8) }
        return value
    }

    static func renamed(_ text: String, _ map: [String: String]) -> String {
        return map.reduce(text) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
    }

    /// Les pauses vivent dans un fichier à part : une copie du jour sans elles changerait tes heures payées.
    static let breaksFile: String = "breaks.json"

    static func readFiles(directory: URL) -> [String: String] {
        let urls: [URL] = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                                         options: [.skipsHiddenFiles])) ?? []
        var result: [String: String] = [:]
        for url in urls where isSafe(fileName: url.lastPathComponent) {
            guard let data = try? Data(contentsOf: url), data.count <= maxFileBytes,
                  let text = String(data: data, encoding: .utf8) else { continue }
            result[url.lastPathComponent] = text
        }
        return result
    }

    static func readPreferences(_ defaults: UserDefaults) -> Data? {
        let kept: [String: Any] = defaults.dictionaryRepresentation().filter { isSaved(key: $0.key) }
        if kept.isEmpty { return nil }
        return try? PropertyListSerialization.data(fromPropertyList: kept, format: .binary, options: 0)
    }

    static func decodePreferences(_ data: Data?) -> [String: Any] {
        guard let data = data,
              let raw = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dictionary = raw as? [String: Any] else { return [:] }
        return dictionary.filter { isSaved(key: $0.key) }
    }

    /// Fusionne les fichiers : ce qui n'existe que sur le téléphone reste. Renvoie les fichiers changés, avec leur texte d'avant (nil = nouveau).
    @discardableResult
    static func mergeFiles(_ files: [String: String], prefersBackup: Bool, directory: URL) -> [String: String?] {
        var before: [String: String?] = [:]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        for (name, text) in files where isSafe(fileName: name) {
            let url: URL = directory.appendingPathComponent(name)
            let current: String? = (try? Data(contentsOf: url)).flatMap { String(data: $0, encoding: .utf8) }
            let next: String = current.map { JSONMerge.merged(current: $0, backup: text, prefersBackup: prefersBackup) } ?? text
            if next == current { continue }
            if (try? Data(next.utf8).write(to: url, options: [.atomic])) != nil {
                before.updateValue(current, forKey: name)
            }
        }
        return before
    }

    /// Remet les fichiers exactement comme avant une fusion.
    static func undoFiles(_ before: [String: String?], directory: URL) {
        for (name, text) in before where isSafe(fileName: name) {
            let url: URL = directory.appendingPathComponent(name)
            if let text = text {
                try? Data(text.utf8).write(to: url, options: [.atomic])
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    /// Pose les réglages de la sauvegarde. Sans `prefersBackup`, seulement ceux qui ne sont pas encore réglés ici.
    static func applyPreferences(_ data: Data?, renaming map: [String: String] = [:], prefersBackup: Bool, defaults: UserDefaults) {
        for (key, value) in renamed(decodePreferences(data), map) as? [String: Any] ?? [:] where prefersBackup || defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
    }
}

/// Fusion de deux textes JSON sans connaître leur modèle.
enum JSONMerge {
    static func merged(current: String, backup: String, prefersBackup: Bool) -> String {
        guard let a = try? JSONSerialization.jsonObject(with: Data(current.utf8), options: [.fragmentsAllowed]),
              let b = try? JSONSerialization.jsonObject(with: Data(backup.utf8), options: [.fragmentsAllowed]) else {
            // Fichier du téléphone illisible : la sauvegarde vaut mieux que rien. Sauvegarde illisible : on ne touche à rien.
            let backupIsValid: Bool = (try? JSONSerialization.jsonObject(with: Data(backup.utf8), options: [.fragmentsAllowed])) != nil
            return backupIsValid ? backup : current
        }
        let result: Any = mergeValue(a, b, prefersBackup: prefersBackup)
        guard let data = try? JSONSerialization.data(withJSONObject: result, options: [.fragmentsAllowed, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return current }
        return text
    }

    private static func mergeValue(_ a: Any, _ b: Any, prefersBackup: Bool) -> Any {
        if let da = a as? [String: Any], let db = b as? [String: Any] {
            var result: [String: Any] = da
            for (key, value) in db {
                if let mine = da[key] {
                    result[key] = mergeValue(mine, value, prefersBackup: prefersBackup)
                } else {
                    result[key] = value
                }
            }
            return result
        }
        if let la = identified(a), let lb = identified(b) {
            var order: [String] = la.map { $0.id }
            var byID: [String: Any] = [:]
            for item in la { byID[item.id] = item.value }
            for item in lb {
                if byID[item.id] == nil {
                    order.append(item.id)
                    byID[item.id] = item.value
                } else if prefersBackup {
                    byID[item.id] = item.value
                }
            }
            return order.compactMap { byID[$0] }
        }
        return prefersBackup ? b : a
    }

    /// Une liste d'objets portant tous un identifiant `id` ou `uid` distinct (une liste vide convient). Toute autre liste ne se fusionne pas.
    private static func identified(_ value: Any) -> [(id: String, value: Any)]? {
        guard let list = value as? [Any] else { return nil }
        var result: [(id: String, value: Any)] = []
        var seen: Set<String> = []
        for element in list {
            guard let object = element as? [String: Any], let id = (object["id"] ?? object["uid"]) as? String,
                  !seen.contains(id) else { return nil }
            seen.insert(id)
            result.append((id: id, value: element))
        }
        return result
    }
}
