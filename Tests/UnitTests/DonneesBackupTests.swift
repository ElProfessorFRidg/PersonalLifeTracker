import XCTest
import SwiftData
@testable import PersonalLifeTracker

/// Sauvegarde, import et fusion : rien ne se perd, dans aucun sens.
@MainActor
final class DonneesBackupTests: XCTestCase {
    private func item(_ uid: String, _ start: Date, _ end: Date?, note: String = "", place: String? = nil) -> ExportedSession {
        return ExportedSession(uid: uid, activity: "work", start: start, end: end, chosenStart: nil, chosenEnd: nil, source: "manual",
                               isConfirmed: true, note: note, timeZoneID: "UTC", createdAt: start, placeUID: place)
    }

    private func place(_ uid: String, _ name: String, latitude: Double = 48.85) -> ExportedPlace {
        return ExportedPlace(uid: uid, name: name, type: "taf", latitude: latitude, longitude: 2.35, radius: 100, address: "",
                             alsoWorksHere: false, createdAt: nov16(0, 0))
    }

    private func document(_ places: [ExportedPlace], _ sessions: [ExportedSession]) -> ExportDocument {
        return DataExport.makeDocument(places: places, sessions: sessions, exportedAt: nov16(20, 0))
    }

    // MARK: Lecture

    func testVersionOneFileIsStillReadable() throws {
        let text: String = """
        {"app":"PersonalLifeTracker","formatVersion":1,"exportedAt":"2026-11-16T20:00:00Z","places":[],"sessions":[
        {"uid":"A","activity":"work","start":"2026-11-16T09:00:00Z","end":"2026-11-16T17:00:00Z","source":"gps","isConfirmed":true,
        "note":"","timeZoneID":"UTC","createdAt":"2026-11-16T09:00:00Z"}]}
        """
        let doc: ExportDocument = try DataExport.importDocument(Data(text.utf8))
        XCTAssertEqual(doc.sessions.first?.end, nov16(17, 0))
        XCTAssertNil(doc.contracts)
        XCTAssertNil(doc.moduleFiles)
    }

    func testForeignRecentAndBrokenFilesAreRefused() throws {
        var foreign: ExportDocument = document([], [])
        foreign.app = "AutreApp"
        let foreignData: Data = try DataExport.encode(foreign)
        XCTAssertThrowsError(try DataExport.importDocument(foreignData)) { (e: Error) in XCTAssertEqual(e as? DataImportError, .notOurs) }
        var recent: ExportDocument = document([], [])
        recent.formatVersion = 99
        let recentData: Data = try DataExport.encode(recent)
        XCTAssertThrowsError(try DataExport.importDocument(recentData)) { (e: Error) in XCTAssertEqual(e as? DataImportError, .tooRecent) }
        XCTAssertThrowsError(try DataExport.importDocument(Data("bonjour".utf8))) { (e: Error) in XCTAssertEqual(e as? DataImportError, .unreadable) }
    }

    // MARK: Fusion

    func testMergeAddsWithoutErasingOrOverwriting() {
        let current: ExportDocument = document([], [item("A", nov16(9, 0), nov16(17, 0), note: "actuel"), item("B", nov17(9, 0), nov17(10, 0))])
        let backup: ExportDocument = document([], [item("A", nov16(9, 0), nov16(17, 0), note: "ancien"), item("C", nov16(18, 0), nov16(19, 0))])
        let kept: ExportDocument = BackupMerge.merged(current: current, backup: backup, prefersBackup: false)
        XCTAssertEqual(kept.sessions.map { $0.uid }, ["A", "B", "C"])
        XCTAssertEqual(kept.sessions.first?.note, "actuel")
        let old: ExportDocument = BackupMerge.merged(current: current, backup: backup, prefersBackup: true)
        XCTAssertEqual(old.sessions.map { $0.uid }, ["A", "B", "C"])
        XCTAssertEqual(old.sessions.first?.note, "ancien")
        let preview: BackupPreview = BackupMerge.preview(current: current, backup: backup)
        XCTAssertEqual(preview.newSessions, 1)
        XCTAssertEqual(preview.changedSessions, 1)
        XCTAssertEqual(preview.backupSessions, 2)
    }

    func testMergeNeverErasesWhatTheBackupDoesNotContain() {
        var current: ExportDocument = document([], [])
        current.leaves = [ExportedLeave(uid: "L", startDay: nov16(0, 0), endDay: nov16(0, 0), kind: "paid", note: "", employerUID: nil, createdAt: nov16(0, 0))]
        let merged: ExportDocument = BackupMerge.merged(current: current, backup: document([], []), prefersBackup: true)
        XCTAssertEqual(merged.leaves?.map { $0.uid }, ["L"])
    }

    func testRunningSessionOfABackupComesBackClosed() {
        let backup: ExportDocument = document([], [item("R", nov16(18, 0), nil)])
        let merged: ExportDocument = BackupMerge.merged(current: document([], []), backup: backup, prefersBackup: false)
        XCTAssertEqual(merged.sessions.first?.end, nov16(20, 0))
        XCTAssertEqual(merged.sessions.first?.isConfirmed, false)
        // Terminée depuis sur le téléphone : elle ne se rouvre pas, même en préférant la sauvegarde.
        let done: ExportDocument = document([], [item("R", nov16(18, 0), nov16(21, 0))])
        XCTAssertEqual(BackupMerge.merged(current: done, backup: backup, prefersBackup: true).sessions.first?.end, nov16(21, 0))
    }

    func testRecreatedPlaceIsNotDuplicated() {
        let current: ExportDocument = document([place("NEW", "Épicerie")], [])
        let backup: ExportDocument = document([place("OLD", "epicerie", latitude: 48.8505), place("FAR", "Épicerie", latitude: 48.95)],
                                              [item("A", nov16(9, 0), nov16(17, 0), place: "OLD")])
        let merged: ExportDocument = BackupMerge.merged(current: current, backup: backup, prefersBackup: false)
        XCTAssertEqual(merged.places.map { $0.uid }, ["NEW", "FAR"])
        XCTAssertEqual(merged.sessions.first?.placeUID, "NEW")
    }

    func testJSONMergeKeepsBothSides() {
        let mine: String = "[{\"id\":\"a\",\"v\":1}]"
        let theirs: String = "[{\"id\":\"a\",\"v\":2},{\"id\":\"b\",\"v\":3}]"
        XCTAssertEqual(JSONMerge.merged(current: mine, backup: theirs, prefersBackup: false), "[{\"id\":\"a\",\"v\":1},{\"id\":\"b\",\"v\":3}]")
        XCTAssertEqual(JSONMerge.merged(current: mine, backup: theirs, prefersBackup: true), "[{\"id\":\"a\",\"v\":2},{\"id\":\"b\",\"v\":3}]")
        XCTAssertEqual(JSONMerge.merged(current: mine, backup: "{cassé", prefersBackup: true), mine)
        XCTAssertEqual(JSONMerge.merged(current: "{\"x\":1}", backup: "{\"x\":2,\"y\":3}", prefersBackup: false), "{\"x\":1,\"y\":3}")
    }

    // MARK: Fichiers et réglages

    func testModuleFilesMergeAndUndo() throws {
        let directory: URL = FileManager.default.temporaryDirectory.appendingPathComponent("PLT-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("{\"x\":1}".utf8).write(to: directory.appendingPathComponent("a.json"))
        let before: [String: String?] = BackupSideData.mergeFiles(["a.json": "{\"y\":2}", "b.json": "[]", "../c.json": "[]"],
                                                                 prefersBackup: false, directory: directory)
        XCTAssertEqual(BackupSideData.readFiles(directory: directory), ["a.json": "{\"x\":1,\"y\":2}", "b.json": "[]"])
        BackupSideData.undoFiles(before, directory: directory)
        XCTAssertEqual(BackupSideData.readFiles(directory: directory), ["a.json": "{\"x\":1}"])
    }

    func testPreferencesTravelWithoutTheLock() {
        let source: (defaults: UserDefaults, name: String) = makeIsolatedDefaults()
        let target: (defaults: UserDefaults, name: String) = makeIsolatedDefaults()
        defer {
            source.defaults.removePersistentDomain(forName: source.name)
            target.defaults.removePersistentDomain(forName: target.name)
        }
        source.defaults.set("a", forKey: "plt.exemple.un")
        source.defaults.set("a", forKey: "plt.exemple.deux")
        source.defaults.set(true, forKey: SecurityKeys.lockOn)
        target.defaults.set("b", forKey: "plt.exemple.deux")
        let data: Data? = BackupSideData.readPreferences(source.defaults)
        BackupSideData.applyPreferences(data, prefersBackup: false, defaults: target.defaults)
        XCTAssertEqual(target.defaults.string(forKey: "plt.exemple.un"), "a")
        XCTAssertEqual(target.defaults.string(forKey: "plt.exemple.deux"), "b")
        XCTAssertFalse(target.defaults.bool(forKey: SecurityKeys.lockOn))
        XCTAssertFalse(BackupSideData.isSaved(key: FolderBackupService.bookmarkKey))
    }

    // MARK: Base

    func testEveryFamilySurvivesARoundTrip() throws {
        let source: ModelContainer = try AppModelContainer.make(inMemory: true)
        let from: ModelContext = source.mainContext
        let employer: Employer = Employer(name: "Épicerie")
        from.insert(employer)
        let contract: Contract = Contract(kind: .cdd, startDate: nov16(0, 0), endDate: nov17(0, 0), weeklyHours: 12, employer: nil)
        contract.hourlyGrossRate = 12.5
        from.insert(contract)
        contract.employer = employer
        from.insert(PayRate(contractUID: contract.uid, effectiveDate: nov16(0, 0), hourlyGross: 13))
        from.insert(PlannedShift(start: nov17(17, 0), end: nov17(21, 0), activity: .work, employerUID: employer.uid))
        from.insert(LeaveEntry(startDay: nov17(0, 0), endDay: nov17(0, 0), kindRaw: "paid", note: "", employerUID: nil))
        from.insert(DetectionEvent(kind: .arrivalConfirmed, date: nov16(9, 0), detail: "ok"))
        try from.save()

        var written: ExportDocument = try UndoSnapshots.currentDocument(context: from, now: nov16(20, 0))
        try BackupRecords.fillJournal(&written, context: from)
        let read: ExportDocument = try DataExport.importDocument(try DataExport.encode(written))

        let target: ModelContainer = try AppModelContainer.make(inMemory: true)
        let to: ModelContext = target.mainContext
        try UndoSnapshots.replaceAll(with: read, context: to)
        let contracts: [Contract] = try to.fetch(FetchDescriptor<Contract>())
        XCTAssertEqual(contracts.first?.employer?.name, "Épicerie")
        XCTAssertEqual(contracts.first?.kindRaw, "cdd")
        XCTAssertEqual(contracts.first?.hourlyGrossRate, 12.5)
        XCTAssertEqual(try to.fetch(FetchDescriptor<PayRate>()).first?.hourlyGross, 13)
        XCTAssertEqual(try to.fetch(FetchDescriptor<PlannedShift>()).first?.end, nov17(21, 0))
        XCTAssertEqual(try to.fetch(FetchDescriptor<LeaveEntry>()).count, 1)
        XCTAssertEqual(try to.fetch(FetchDescriptor<DetectionEvent>()).first?.detail, "ok")

        // Un fichier au format 1 ne parle pas des contrats : ils restent.
        try UndoSnapshots.replaceAll(with: document([], []), context: to)
        XCTAssertEqual(try to.fetch(FetchDescriptor<Contract>()).count, 1)
    }

    func testDemoDataIsCompleteAndClosed() throws {
        let container: ModelContainer = try AppModelContainer.make(inMemory: true)
        try DemoStage.fill(container.mainContext, now: nov17(12, 0), calendar: TestCalendar.utc)
        let sessions: [WorkSession] = try container.mainContext.fetch(FetchDescriptor<WorkSession>())
        // Six semaines entières, 3 jours de taf et 3 jours de cours chacune, puis le cours de lundi : le 17 novembre est un mardi.
        XCTAssertEqual(sessions.count, 37)
        XCTAssertTrue(sessions.allSatisfy { $0.endDate != nil })
        XCTAssertEqual(try container.mainContext.fetch(FetchDescriptor<Contract>()).first?.employer?.name, "Épicerie Démo")
    }

    // MARK: Emploi ressaisi après réinstallation

    private func employment(_ prefix: String, hours: Double) -> ExportDocument {
        var doc: ExportDocument = document([], [])
        doc.employers = [ExportedEmployer(uid: prefix + "E", name: "Boulangerie Lune", colorHex: nil, conventionID: nil, createdAt: nov16(0, 0))]
        doc.contracts = [ExportedContract(uid: prefix + "C", kind: "cdd", start: nov16(0, 0), end: nil, weeklyHours: hours, hourlyGross: nil,
                                          trialEnd: nil, employerUID: prefix + "E", placeUIDs: [], createdAt: nov16(0, 0))]
        doc.rates = [ExportedRate(uid: prefix + "R", contractUID: prefix + "C", effective: nov16(0, 0), hourlyGross: 12, note: "")]
        doc.shifts = [ExportedShift(uid: prefix + "S", start: nov17(9, 0), end: nov17(12, 0), activity: "work", placeUID: nil,
                                    employerUID: prefix + "E", source: "manual", note: "", createdAt: nov16(0, 0))]
        return doc
    }

    func testRetypedEmploymentIsNotDoubled() {
        let merged: ExportDocument = BackupMerge.merged(current: employment("new", hours: 10), backup: employment("old", hours: 10),
                                                        prefersBackup: false)
        XCTAssertEqual(merged.employers?.map { $0.uid }, ["newE"])
        XCTAssertEqual(merged.contracts?.map { $0.uid }, ["newC"])
        XCTAssertEqual(merged.rates?.map { $0.uid }, ["newR"])
        XCTAssertEqual(merged.shifts?.map { $0.uid }, ["newS"])
    }

    /// L'app réinstallée, l'employeur et la session ressaisis : la fiche de paie et la pause de la sauvegarde les retrouvent.
    func testModuleFilesFollowTheNewIdentifiers() {
        var now: ExportDocument = employment("new", hours: 10)
        var old: ExportDocument = employment("old", hours: 10)
        now.sessions = [item("S2", nov16(9, 0), nov16(17, 0), place: nil)]
        old.sessions = [item("S1", nov16(9, 0), nov16(17, 0), place: nil), item("S3", nov17(9, 0), nov17(17, 0), place: nil)]
        let map: [String: String] = BackupMerge.renamed(current: now, backup: old)
        XCTAssertEqual(map["oldE"], "newE")
        XCTAssertEqual(map["S1"], "S2")
        XCTAssertNil(map["S3"])
        XCTAssertEqual(BackupSideData.renamed("{\"oldE|2026-11\":52000}", map), "{\"newE|2026-11\":52000}")
        let settings: [String: Any] = BackupSideData.renamed(["plt.x.oldE": Data("[\"S1\"]".utf8), "plt.y": true] as [String: Any], map) as? [String: Any] ?? [:]
        XCTAssertEqual(settings["plt.x.newE"] as? Data, Data("[\"S2\"]".utf8))
        XCTAssertEqual(settings["plt.y"] as? Bool, true)
    }

    func testRetypedContractWithOtherHoursCanStillBeRecovered() {
        let merged: ExportDocument = BackupMerge.merged(current: employment("new", hours: 10), backup: employment("old", hours: 15),
                                                        prefersBackup: true)
        XCTAssertEqual(merged.contracts?.count, 1)
        XCTAssertEqual(merged.contracts?.first?.weeklyHours, 15)
    }

    func testTwoShiftsOfTheSameBackupAreNeverCollapsed() {
        var backup: ExportDocument = employment("old", hours: 10)
        backup.shifts?.append(ExportedShift(uid: "twin", start: nov17(9, 0), end: nov17(12, 0), activity: "work", placeUID: nil,
                                            employerUID: "oldE", source: "manual", note: "", createdAt: nov16(0, 0)))
        let merged: ExportDocument = BackupMerge.merged(current: employment("new", hours: 10), backup: backup, prefersBackup: false)
        XCTAssertEqual(merged.shifts?.map { $0.uid }, ["newS", "twin"])
    }
}
