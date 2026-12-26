import Foundation

/// Un fichier qui ne se relit plus en entier : garde tout ce qui se lit, ne perd que l'élément abîmé. Pur.
enum JSONRepair {
    static let copyExtension: String = "abime"
    /// Au-delà, plus la peine d'en parler.
    static let recentDays: Double = 30

    /// Les originaux gardés de côté depuis moins d'un mois.
    static func recentCopies(in folder: URL, now: Date) -> [URL] {
        let files: [URL] = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { (file: URL) -> Bool in
            guard file.pathExtension == copyExtension,
                  let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { return false }
            return now.timeIntervalSince(date) < recentDays * 86_400
        }
    }

    static func value<Value: Codable>(from data: Data, defaultValue: Value) -> Value? {
        guard let raw = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        if let list = raw as? [Any] {
            let kept: [Any] = readable(list) { decode(Value.self, $0) != nil }
            return kept.isEmpty ? nil : decode(Value.self, kept)
        }
        guard let found = raw as? [String: Any],
              let known = try? JSONEncoder().encode(defaultValue),
              let start = (try? JSONSerialization.jsonObject(with: known, options: [.fragmentsAllowed])) as? [String: Any],
              decode(Value.self, start) != nil else { return nil }
        // Champ par champ, à partir de la valeur de départ : ce qui manque ou ne se lit pas y reste.
        var result: [String: Any] = start
        for (key, value) in found {
            func reads(_ candidate: Any) -> Bool {
                var next: [String: Any] = result
                next[key] = candidate
                return decode(Value.self, next) != nil
            }
            if reads(value) {
                result[key] = value
            } else if let list = value as? [Any] {
                let kept: [Any] = readable(list, reads)
                if !kept.isEmpty { result[key] = kept }
            } else if let entries = value as? [String: Any] {
                let kept: [String: Any] = entries.filter { reads([$0.key: $0.value]) }
                if !kept.isEmpty { result[key] = kept }
            }
        }
        return decode(Value.self, result)
    }

    /// Les éléments qui se lisent seuls. Un dictionnaire dont la clé n'est pas un texte s'écrit clé, valeur, clé, valeur.
    private static func readable(_ list: [Any], _ reads: (Any) -> Bool) -> [Any] {
        let alone: [Any] = list.filter { reads([$0]) }
        if !alone.isEmpty || list.count % 2 != 0 { return alone }
        return stride(from: 0, to: list.count, by: 2).flatMap { (index: Int) -> [Any] in
            let pair: [Any] = [list[index], list[index + 1]]
            return reads(pair) ? pair : []
        }
    }

    private static func decode<Value: Decodable>(_ type: Value.Type, _ object: Any) -> Value? {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed]) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
