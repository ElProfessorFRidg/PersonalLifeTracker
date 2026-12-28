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

    /// Lit une valeur gardée par une version d'avant : entière, sinon complétée, sinon ce qui se lit encore.
    static func read<Value: Codable>(_ type: Value.Type, from data: Data, defaultValue: Value? = nil) throws -> Value {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            if let found = value(from: data, defaultValue: defaultValue) { return found }
            throw error
        }
    }

    /// Un champ ajouté par une mise à jour manque dans ce qui a été gardé avant : rien n'est abîmé, il prend sa valeur de départ.
    static func completed<Value: Codable>(from data: Data, defaultValue: Value? = nil) -> Value? {
        guard let raw = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        return decode(Value.self, filled(raw, as: Value.self, from: object(defaultValue)))
    }

    private static func object<Value: Encodable>(_ value: Value?) -> Any? {
        guard let value = value, let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    // MARK: Champs manquants

    /// Remplit un par un les champs que le décodeur réclame. S'arrête à la première autre erreur.
    private static func filled<Value: Decodable>(_ raw: Any, as type: Value.Type, from start: Any?) -> Any {
        var tree: Any = raw
        for _ in 0..<300 {
            guard let gap = problem(type, tree), gap.isMissing else { return tree }
            let path: [CodingKey] = Array(gap.path.dropLast())
            guard let key = gap.path.last else { return tree }
            var isFilled: Bool = false
            for make in candidates(key.stringValue, known: start.flatMap { node(in: $0, at: gap.path[...]) }) {
                let next: Any = adding(make, for: key.stringValue, to: tree, at: path[...])
                if let left = problem(type, next), starts(left.path, with: gap.path), !(left.isMissing && left.path.count > gap.path.count) { continue }
                tree = next
                isFilled = true
                break
            }
            if !isFilled { return tree }
        }
        return tree
    }

    /// La valeur de départ, sinon la plus neutre qui se lit. Un identifiant reste unique.
    private static func candidates(_ key: String, known: Any?) -> [() -> Any] {
        var list: [() -> Any] = known.map { (value: Any) in [{ value }] } ?? []
        list.append { false }
        list.append { 0 }
        if key != "id" { list.append { "" } }
        list.append { [Any]() }
        list.append { [String: Any]() }
        list.append { UUID().uuidString }
        return list
    }

    /// Ce qui bloque la lecture, et où. `isMissing` : le champ n'est pas là.
    private static func problem<Value: Decodable>(_ type: Value.Type, _ object: Any) -> (path: [CodingKey], isMissing: Bool)? {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed]) else { return ([], false) }
        do {
            _ = try JSONDecoder().decode(type, from: data)
            return nil
        } catch DecodingError.keyNotFound(let key, let context) {
            return (context.codingPath + [key], true)
        } catch DecodingError.typeMismatch(_, let context) {
            return (context.codingPath, false)
        } catch DecodingError.valueNotFound(_, let context) {
            return (context.codingPath, false)
        } catch DecodingError.dataCorrupted(let context) {
            return (context.codingPath, false)
        } catch {
            return ([], false)
        }
    }

    private static func starts(_ path: [CodingKey], with other: [CodingKey]) -> Bool {
        return path.count >= other.count && zip(path, other).allSatisfy { $0.stringValue == $1.stringValue }
    }

    private static func node(in tree: Any, at path: ArraySlice<CodingKey>) -> Any? {
        guard let key = path.first else { return tree }
        guard let fields = tree as? [String: Any], let child = fields[key.stringValue] else { return nil }
        return node(in: child, at: path.dropFirst())
    }

    /// Ajoute le champ au bout du chemin. Dans une liste, tous les éléments gardés avant la mise à jour ont le même manque.
    private static func adding(_ make: () -> Any, for key: String, to tree: Any, at path: ArraySlice<CodingKey>) -> Any {
        if let list = tree as? [Any], let index = path.first?.intValue, list.indices.contains(index) {
            var next: [Any] = list
            if path.count == 1 {
                for (offset, one) in list.enumerated() {
                    guard var fields = one as? [String: Any], fields[key] == nil else { continue }
                    fields[key] = make()
                    next[offset] = fields
                }
            } else {
                next[index] = adding(make, for: key, to: list[index], at: path.dropFirst())
            }
            return next
        }
        guard var fields = tree as? [String: Any] else { return tree }
        if let first = path.first {
            guard let child = fields[first.stringValue] else { return tree }
            fields[first.stringValue] = adding(make, for: key, to: child, at: path.dropFirst())
        } else {
            fields[key] = make()
        }
        return fields
    }

    // MARK: Ce qui se lit encore

    static func value<Value: Codable>(from data: Data, defaultValue: Value? = nil) -> Value? {
        guard let kept = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        let raw: Any = filled(kept, as: Value.self, from: object(defaultValue))
        if let whole = decode(Value.self, raw) { return whole }
        if let list = raw as? [Any] {
            let kept: [Any] = readable(list) { decode(Value.self, $0) != nil }
            return kept.isEmpty ? nil : decode(Value.self, kept)
        }
        guard let found = raw as? [String: Any],
              let start = object(defaultValue) as? [String: Any],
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
