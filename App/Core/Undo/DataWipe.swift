import Foundation
import SwiftData

/// « Tout supprimer » : la base, les fichiers des modules, leurs données gardées dans les réglages et les instantanés.
/// Les réglages de l'app (thème, devise, fonctions actives, verrouillage) restent.
enum DataWipe {
    static func run(context: ModelContext) throws {
        try context.delete(model: WorkSession.self)
        try context.delete(model: Place.self)
        try context.delete(model: PlannedShift.self)
        try context.delete(model: LeaveEntry.self)
        try context.delete(model: PayRate.self)
        try context.delete(model: Contract.self)
        try context.delete(model: Employer.self)
        try context.delete(model: PlaceSample.self)
        try context.delete(model: DetectionEvent.self)
        try context.save()
        let directory: URL = BackupSideData.defaultDirectory()
        for name in BackupSideData.readFiles(directory: directory).keys {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
        let defaults: UserDefaults = UserDefaults.standard
        for key in keysToRemove(Array(defaults.dictionaryRepresentation().keys)) { defaults.removeObject(forKey: key) }
        BackupLiveStores.syncWithFiles()
        let snapshots: SnapshotStore = SnapshotStore(directory: SnapshotStore.defaultDirectory())
        for info in snapshots.list() { try? snapshots.delete(fileName: info.fileName) }
    }

    /// Ce que l'app a appris de toi, ou que t'as écrit, hors des modules : lieux, trajets, habitudes, dates.
    private static let personal: [String] = [
        "plt.profile.", "plt.places.", "plt.placeaudit.", "plt.placekind.", "plt.discovery.stay", "plt.discovery.stops", "plt.discovery.pending",
        "plt.geofence.open", "plt.travel.", "plt.habits.", "plt.lastStart.", "plt.recovery.", "plt.pendingCorrection", "plt.detection.doubt.",
        "plt.session.", "plt.shift.missed", "plt.late_end.", "plt.late_planning.imports", "plt.planning.profileNames", "plt.planning.codes",
        "plt.planning.dismissedWorkReviews", "plt.planning.pastLogged", "plt.planning.seenHandled", "plt.team.", "plt.exam.", "plt.holiday.worked",
        "plt.intern.", "plt.contract.finished", "plt.school.userBreaks", "plt.trophies.seen", "plt.ticket.", "plt.todo.", "plt.nudges.", "plt.spotlight."
    ]

    /// Pur : clés "plt.<module>.xxx" qui portent des données d'un module, et ton nom. Le verrouillage est gardé.
    static func keysToRemove(_ keys: [String]) -> [String] {
        let prefixes: [String] = ModuleRegistry.all
            .filter { $0.id != "biometric_lock" && $0.id != "privacy_shield" }
            .map { "plt.\($0.id)." } + personal + [ToolHabits.key, IgnoredPicks.key, WeekGoal.key]
        return keys.filter { (key: String) -> Bool in prefixes.contains(where: { key.hasPrefix($0) }) }.sorted()
    }
}
