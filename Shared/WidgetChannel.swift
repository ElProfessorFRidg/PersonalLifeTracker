import Foundation
#if canImport(Security)
import Security
#endif

/// Passage de l'app aux widgets : le dossier partagé, et le trousseau de l'iPhone quand la signature n'accorde aucun dossier.
/// Signées avec le même profil, l'app et l'extension ont le même groupe de trousseau par défaut. Jamais synchronisé avec iCloud.
enum WidgetChannel {
    enum Item: String {
        case snapshot = "widget_snapshot"
        /// Écrit par le widget : la preuve qu'il a bien lu.
        case receipt = "widget_receipt"
    }

    /// Vrai si au moins un passage a pris les données.
    static func write(_ data: Data, _ item: Item) -> Bool {
        var isWritten: Bool = false
        if let url = WidgetAppGroup.fileURLs(item).first {
            // Lisible téléphone verrouillé (après le premier déverrouillage), sinon les widgets de l'écran verrouillé seraient vides.
            isWritten = (try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
        }
        return keychainWrite(data, item) || isWritten
    }

    /// Tout ce qui est lisible, dossiers d'abord. À l'appelant de garder le plus récent.
    static func read(_ item: Item) -> [Data] {
        let files: [Data] = WidgetAppGroup.fileURLs(item).compactMap { try? Data(contentsOf: $0) }
        return files + [keychainRead(item)].compactMap { $0 }
    }

    // MARK: Trousseau

    #if canImport(Security)
    private static func query(_ item: Item) -> [String: Any] {
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "io.github.elprofessorfridg.personallifetracker.widgets",
                kSecAttrAccount as String: item.rawValue]
    }

    private static func keychainWrite(_ data: Data, _ item: Item) -> Bool {
        let values: [String: Any] = [kSecValueData as String: data,
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status: OSStatus = SecItemUpdate(query(item) as CFDictionary, values as CFDictionary)
        if status != errSecItemNotFound { return status == errSecSuccess }
        return SecItemAdd(query(item).merging(values) { (_: Any, new: Any) -> Any in new } as CFDictionary, nil) == errSecSuccess
    }

    private static func keychainRead(_ item: Item) -> Data? {
        var search: [String: Any] = query(item)
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef? = nil
        return SecItemCopyMatching(search as CFDictionary, &found) == errSecSuccess ? found as? Data : nil
    }
    #else
    private static func keychainWrite(_ data: Data, _ item: Item) -> Bool { return false }
    private static func keychainRead(_ item: Item) -> Data? { return nil }
    #endif
}
