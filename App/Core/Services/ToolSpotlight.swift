import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

/// Les fonctions actives dans la recherche de l'iPhone. Que leur nom : ni heures, ni lieux, ni argent. L'index reste sur le téléphone.
@MainActor
enum ToolSpotlight {
    private static let domain: String = "plt.tools"
    nonisolated private static let key: String = "plt.spotlight.signature"

    /// Ne refait rien tant que les fonctions actives et la version ne changent pas.
    static func refresh(active: [ModuleDefinition], defaults: UserDefaults = UserDefaults.standard) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        let version: String = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        let wanted: String = ToolDoors.signature(ids: active.map { $0.id }, version: version)
        if defaults.string(forKey: key) == wanted { return }
        // Siri connaît les mêmes noms.
        LifeTrackerShortcuts.updateAppShortcutParameters()
        let items: [CSSearchableItem] = active.map { item($0) }
        let index: CSSearchableIndex = CSSearchableIndex.default()
        index.deleteSearchableItems(withDomainIdentifiers: [domain]) { (_: Error?) in
            index.indexSearchableItems(items) { (error: Error?) in
                if error == nil { UserDefaults.standard.set(wanted, forKey: ToolSpotlight.key) }
            }
        }
    }

    private static func item(_ module: ModuleDefinition) -> CSSearchableItem {
        let about: CSSearchableItemAttributeSet = CSSearchableItemAttributeSet(contentType: UTType.content)
        about.title = ModuleIcons.shortTitle(for: module)
        about.contentDescription = module.summary
        about.keywords = ToolDoors.words(for: module)
        let item: CSSearchableItem = CSSearchableItem(uniqueIdentifier: module.id, domainIdentifier: domain, attributeSet: about)
        // Sans date de fin : une fonction ne périme pas.
        item.expirationDate = Date.distantFuture
        return item
    }

    /// Écran d'une fonction ouvert : l'iPhone peut le proposer de lui-même aux heures habituelles. Rien ne part vers un autre appareil.
    static let activityType: String = "io.github.elprofessorfridg.personallifetracker.fonction"
    private static let idKey: String = "id"

    static func describe(_ activity: NSUserActivity, moduleID: String) {
        guard let module = ModuleRegistry.definition(for: moduleID) else { return }
        activity.title = ModuleIcons.shortTitle(for: module)
        activity.userInfo = [idKey: moduleID]
        activity.requiredUserInfoKeys = [idKey]
        activity.persistentIdentifier = moduleID
        activity.isEligibleForHandoff = false
        activity.isEligibleForPublicIndexing = false
        activity.isEligibleForPrediction = true
    }

    /// La fonction touchée dans la recherche ou les suggestions de l'iPhone.
    static func moduleID(_ activity: NSUserActivity) -> String? {
        let info: [AnyHashable: Any] = activity.userInfo ?? [:]
        guard let id = (info[CSSearchableItemActivityIdentifier] ?? info[idKey]) as? String else { return nil }
        return ModuleRegistry.definition(for: id) == nil ? nil : id
    }
}
