import Foundation

/// Petit stockage JSON d'une valeur Codable dans un fichier (Application Support par défaut).
/// Sert aux notes, aux pauses : pas de nouveau modèle SwiftData. 100% local.
struct JSONFileStore<Value: Codable> {
    let url: URL

    init(fileName: String, directory: URL? = nil) {
        let base: URL = directory ?? JSONFileStore.defaultDirectory()
        self.url = base.appendingPathComponent(fileName)
    }

    static func defaultDirectory() -> URL {
        let found: [URL] = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        return found.first ?? FileManager.default.temporaryDirectory
    }

    /// Le fichier d'origine quand il ne se relit pas en entier : le prochain enregistrement ne l'efface pas.
    var damagedURL: URL { return url.appendingPathExtension(JSONRepair.copyExtension) }

    /// Lit le fichier. Absent : la valeur par défaut. Abîmé : tout ce qui se lit encore, et l'original gardé à côté.
    func load(defaultValue: Value) -> Value {
        guard let data = try? Data(contentsOf: url) else { return defaultValue }
        if let decoded = try? JSONDecoder().decode(Value.self, from: data) {
            return decoded
        }
        // Gardé par une version d'avant, un champ en moins : rien n'est abîmé, pas de copie à côté.
        if let whole = JSONRepair.completed(from: data, defaultValue: defaultValue) { return whole }
        if (try? Data(contentsOf: damagedURL)) != data { try? data.write(to: damagedURL, options: [.atomic]) }
        return JSONRepair.value(from: data, defaultValue: defaultValue) ?? defaultValue
    }

    /// Écrit le fichier (le dossier est créé au besoin). Renvoie faux en cas d'échec.
    @discardableResult
    func save(_ value: Value) -> Bool {
        do {
            let directory: URL = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
            let data: Data = try JSONEncoder().encode(value)
            try data.write(to: url, options: [.atomic])
            DataRevision.shared.bump()
            return true
        } catch {
            return false
        }
    }
}
