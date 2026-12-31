import Foundation

/// Droits réellement accordés par la signature. Un signeur par certificat (Ksign, Feather…) remplace les nôtres par ceux du profil :
/// le dossier partagé y porte un autre nom, ou n'existe pas. Lecture seule du fichier de l'app. Pur.
enum SignedEntitlements {
    static let groupsKey: String = "com.apple.security.application-groups"

    /// Dossiers partagés accordés, triés : l'app et l'extension choisissent ainsi le même.
    static func groups(_ entitlements: [String: Any]?) -> [String] {
        let list: [String] = (entitlements?[groupsKey] as? [String]) ?? []
        return Set(list.filter { $0.hasPrefix("group.") && !$0.contains("*") }).sorted()
    }

    /// Profil `embedded.mobileprovision` : une plist en clair au milieu d'un fichier signé.
    static func fromProfile(_ data: Data) -> [String: Any]? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), options: [], in: start.lowerBound..<data.endIndex) else { return nil }
        return plist(data.subdata(in: start.lowerBound..<end.upperBound))?["Entitlements"] as? [String: Any]
    }

    /// Exécutable Mach-O : signature, puis bloc des droits.
    static func fromExecutable(_ data: Data) -> [String: Any]? {
        guard let magic = big(data, 0) else { return nil }
        // Plusieurs architectures dans le même fichier.
        if magic == 0xCAFE_BABE {
            guard let count = big(data, 4), count > 0, count < 16 else { return nil }
            for i in 0..<count {
                guard let offset = big(data, 8 + i * 20 + 8) else { return nil }
                if let found = slice(data, at: offset) { return found }
            }
            return nil
        }
        return slice(data, at: 0)
    }

    private static func slice(_ data: Data, at base: Int) -> [String: Any]? {
        guard little(data, base) == 0xFEED_FACF, let commands = little(data, base + 16), commands < 10_000 else { return nil }
        var cursor: Int = base + 32
        for _ in 0..<commands {
            guard let kind = little(data, cursor), let size = little(data, cursor + 4), size >= 8 else { return nil }
            if kind == 0x1D {
                guard let offset = little(data, cursor + 8) else { return nil }
                return signature(data, at: base + offset)
            }
            cursor += size
        }
        return nil
    }

    private static func signature(_ data: Data, at base: Int) -> [String: Any]? {
        guard big(data, base) == 0xFADE_0CC0, let count = big(data, base + 8), count < 100 else { return nil }
        for i in 0..<count {
            guard let offset = big(data, base + 12 + i * 8 + 4) else { return nil }
            let blob: Int = base + offset
            guard big(data, blob) == 0xFADE_7171, let length = big(data, blob + 4), length > 8, blob + length <= data.count else { continue }
            let from: Data.Index = data.startIndex + blob
            return plist(data.subdata(in: (from + 8)..<(from + length)))
        }
        return nil
    }

    private static func plist(_ data: Data) -> [String: Any]? {
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
    }

    private static func big(_ data: Data, _ offset: Int) -> Int? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        let i: Data.Index = data.startIndex + offset
        return Int(data[i]) << 24 | Int(data[i + 1]) << 16 | Int(data[i + 2]) << 8 | Int(data[i + 3])
    }

    private static func little(_ data: Data, _ offset: Int) -> Int? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        let i: Data.Index = data.startIndex + offset
        return Int(data[i + 3]) << 24 | Int(data[i + 2]) << 16 | Int(data[i + 1]) << 8 | Int(data[i])
    }
}
