import Foundation
import SwiftData
import UIKit

/// Un fichier de sauvegarde du dossier choisi. La date vient de son nom : la liste ne télécharge rien.
struct FolderBackupFile: Identifiable, Equatable {
    let name: String
    let date: Date

    var id: String { return name }
}

enum FolderBackupError: Error {
    case noFolder
    case accessLost
    case writeFailed
}

/// Dossier choisi dans Fichiers : signet durable, écriture vérifiée, liste, lecture. Fonctions bloquantes : hors du fil principal pour lire et écrire.
enum FolderBackupService {
    static let bookmarkKey: String = "plt.folder_backup.bookmark"
    static let folderNameKey: String = "plt.folder_backup.folderName"
    static let lastSuccessKey: String = "plt.folder_backup.lastSuccess"
    static let lastErrorKey: String = "plt.folder_backup.lastError"

    static let automaticKey: String = "plt.folder_backup.auto"

    static var isAutomatic: Bool { return (UserDefaults.standard.object(forKey: automaticKey) as? Bool) ?? true }

    static var hasFolder: Bool { return UserDefaults.standard.data(forKey: bookmarkKey) != nil }

    static var lastSuccess: Date? {
        let value: Double = UserDefaults.standard.double(forKey: lastSuccessKey)
        return value > 0 ? Date(timeIntervalSince1970: value) : nil
    }

    static func remember(folder: URL) throws {
        let access: Bool = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        let data: Data = try folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        let defaults: UserDefaults = UserDefaults.standard
        defaults.set(data, forKey: bookmarkKey)
        defaults.set(folder.lastPathComponent, forKey: folderNameKey)
        defaults.set(true, forKey: automaticKey)
        defaults.removeObject(forKey: lastSuccessKey)
        defaults.removeObject(forKey: lastErrorKey)
    }

    /// Oublie le dossier. Les fichiers déjà écrits restent où ils sont.
    static func forget() {
        for key in [bookmarkKey, folderNameKey, lastSuccessKey, lastErrorKey] { UserDefaults.standard.removeObject(forKey: key) }
    }

    /// Ouvre l'accès au dossier le temps de `body`.
    private static func withFolder<T>(_ body: (URL) throws -> T) throws -> T {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { throw FolderBackupError.noFolder }
        var stale: Bool = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
            throw FolderBackupError.accessLost
        }
        guard url.startAccessingSecurityScopedResource() else { throw FolderBackupError.accessLost }
        defer { url.stopAccessingSecurityScopedResource() }
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(fresh, forKey: bookmarkKey)
        }
        return try body(url)
    }

    static func names(in folder: URL) -> [String] {
        let urls: [URL] = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [])) ?? []
        return urls.map { FolderBackupRules.realName($0.lastPathComponent) }
    }

    static func list(calendar: Calendar) throws -> [FolderBackupFile] {
        let all: [String] = try withFolder { names(in: $0) }
        let files: [FolderBackupFile] = all.compactMap { (name: String) -> FolderBackupFile? in
            return FolderBackupRules.date(fromFileName: name, calendar: calendar).map { FolderBackupFile(name: name, date: $0) }
        }
        return files.sorted { $0.date > $1.date }
    }

    /// Écrit, relit pour vérifier, puis fait le ménage. Note la réussite ou l'erreur.
    static func write(_ data: Data, now: Date, calendar: Calendar) throws {
        do {
            try withFolder { (folder: URL) -> Void in
                let url: URL = folder.appendingPathComponent(FolderBackupRules.fileName(now, calendar: calendar))
                var coordinationError: NSError? = nil
                var isValid: Bool = false
                NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { (target: URL) in
                    if (try? data.write(to: target, options: [.atomic])) != nil {
                        isValid = (try? Data(contentsOf: target)) == data
                    }
                }
                if !isValid { throw FolderBackupError.writeFailed }
                for name in FolderBackupRules.toDelete(names(in: folder), calendar: calendar) {
                    let old: URL = folder.appendingPathComponent(name)
                    NSFileCoordinator().coordinate(writingItemAt: old, options: .forDeleting, error: nil) { (target: URL) in
                        try? FileManager.default.removeItem(at: target)
                    }
                }
            }
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: lastSuccessKey)
            UserDefaults.standard.removeObject(forKey: lastErrorKey)
        } catch {
            UserDefaults.standard.set(message(for: error), forKey: lastErrorKey)
            throw error
        }
    }

    static func read(_ file: FolderBackupFile) throws -> Data {
        return try withFolder { (folder: URL) -> Data in
            return try coordinatedRead(folder.appendingPathComponent(file.name))
        }
    }

    /// Fichier choisi dans Fichiers (import).
    static func readPicked(_ url: URL) throws -> Data {
        let access: Bool = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return try coordinatedRead(url)
    }

    /// La lecture coordonnée déclenche le téléchargement iCloud si besoin.
    private static func coordinatedRead(_ url: URL) throws -> Data {
        var coordinationError: NSError? = nil
        var result: Data? = nil
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { (target: URL) in
            result = try? Data(contentsOf: target)
        }
        guard let data = result else { throw DataImportError.unreadable }
        return data
    }

    static func message(for error: Error) -> String {
        if let known = error as? DataImportError { return known.message }
        guard let known = error as? FolderBackupError else { return "La sauvegarde n'a pas marché. Réessaie." }
        switch known {
        case .noFolder: return "Choisis d'abord un dossier."
        case .accessLost: return "Je n'ai plus accès au dossier. Il a peut-être été déplacé ou supprimé. Choisis-le à nouveau."
        case .writeFailed: return "Je n'ai pas pu écrire dans le dossier. Vérifie la place libre."
        }
    }
}

/// Restauration : copie de sécurité d'abord, fusion ensuite, annulable.
@MainActor
enum BackupRestorer {
    static func apply(_ backup: ExportDocument, prefersBackup: Bool, context: ModelContext, undoCenter: UndoCenter?) throws {
        let now: Date = Date()
        let before: ExportDocument = try UndoSnapshots.currentDocument(context: context, now: now)
        // Sans copie de sécurité, on ne touche à rien.
        try SnapshotStore(directory: SnapshotStore.defaultDirectory()).write(before)

        var current: ExportDocument = before
        try BackupRecords.fillJournal(&current, context: context)
        let merged: ExportDocument = BackupMerge.merged(current: current, backup: backup, prefersBackup: prefersBackup)
        try UndoSnapshots.replaceAll(with: merged, context: context)

        let directory: URL = BackupSideData.defaultDirectory()
        let map: [String: String] = BackupMerge.renamed(current: current, backup: backup)
        let files: [String: String] = (backup.moduleFiles ?? [:]).mapValues { BackupSideData.renamed($0, map) }
        let changedFiles: [String: String?] = BackupSideData.mergeFiles(files, prefersBackup: prefersBackup, directory: directory)
        BackupSideData.applyPreferences(backup.preferences, renaming: map, prefersBackup: prefersBackup, defaults: UserDefaults.standard)
        BackupLiveStores.syncWithFiles()

        undoCenter?.register(message: "Sauvegarde restaurée") {
            try? UndoSnapshots.replaceAll(with: before, context: context)
            BackupSideData.undoFiles(changedFiles, directory: directory)
            BackupLiveStores.syncWithFiles()
        }
    }
}

/// Temps accordé par iOS pour finir une écriture, rendu une seule fois.
@MainActor
final class BackgroundTaskBox {
    var id: UIBackgroundTaskIdentifier = .invalid

    func end() {
        if id == .invalid { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// Travail discret au passage en arrière-plan : sauvegarde du jour et scellé. Appelé par SecurityOverlay avec la vraie base.
@MainActor
enum DonneesBackground {
    static func run(context: ModelContext, sealOn: Bool) {
        if sealOn { TamperLogStore.seal(context: context) }
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        guard FolderBackupService.isAutomatic, FolderBackupService.hasFolder,
              FolderBackupRules.isDue(last: FolderBackupService.lastSuccess, now: now, calendar: calendar),
              let document = try? UndoSnapshots.fullDocument(context: context, now: now), !document.isEmpty,
              let data = try? DataExport.encode(document) else { return }
        let application: UIApplication = UIApplication.shared
        let box: BackgroundTaskBox = BackgroundTaskBox()
        box.id = application.beginBackgroundTask(withName: "plt.folder_backup") {
            MainActor.assumeIsolated { box.end() }
        }
        Task { @MainActor in
            await Task.detached(priority: .utility) { () -> Void in
                try? FolderBackupService.write(data, now: now, calendar: calendar)
            }.value
            box.end()
        }
    }
}

/// Journal scellé, dans son fichier de module.
@MainActor
enum TamperLogStore {
    static let file: JSONFileStore<TamperLog> = JSONFileStore<TamperLog>(fileName: "module_tamper_log.json")

    static func facts(context: ModelContext) -> [SessionFact]? {
        guard let all = try? context.fetch(FetchDescriptor<WorkSession>()) else { return nil }
        return all.map { $0.trustFact }
    }

    static func load() -> TamperLog { return file.load(defaultValue: TamperLog()) }

    /// Le fichier existe mais ne se lit plus : abîmé ou modifié à la main.
    static var isUnreadable: Bool {
        guard let data = try? Data(contentsOf: file.url) else { return false }
        return (try? JSONDecoder().decode(TamperLog.self, from: data)) == nil
    }

    /// Ne réécrit rien si rien n'a changé, ni si la chaîne est déjà cassée (on ne cache pas le problème).
    @discardableResult
    static func seal(context: ModelContext) -> TamperLog {
        let log: TamperLog = load()
        if DemoMode.shared.isOn || isUnreadable { return log }
        if case .broken = TamperChain.verify(log) { return log }
        guard let sessions = facts(context: context) else { return log }
        let next: TamperLog = TamperChain.sealed(log, sessions: sessions, now: Date())
        if next != log { file.save(next) }
        return next
    }
}

extension WorkSession {
    var trustFact: SessionFact {
        return SessionFact(id: uid, activity: activity, start: startDate, end: endDate, chosenStart: chosenStart, chosenEnd: chosenEnd,
                           source: source, isConfirmed: isConfirmed, note: note, placeID: place?.uid, placeName: place?.name)
    }
}

extension DetectionEvent {
    var trustEvent: TrustEvent {
        return TrustEvent(date: date, kind: kind, placeID: placeUID, sessionID: DataTrustRules.sessionID(inDetail: detail),
                          isPlanned: detail.hasPrefix(DataTrustRules.plannedDetail))
    }
}
