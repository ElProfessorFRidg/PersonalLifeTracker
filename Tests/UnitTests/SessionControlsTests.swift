import XCTest
import SwiftData
@testable import PersonalLifeTracker

/// Les gestes sur une session, avec une base en mémoire : démarrer, arrêter, supprimer, tout confirmer, annuler.
@MainActor
final class SessionControlsTests: XCTestCase {
    private func makeContext() throws -> ModelContext {
        return ModelContext(try AppModelContainer.make(inMemory: true))
    }

    private func all(_ context: ModelContext) throws -> [WorkSession] {
        return try context.fetch(FetchDescriptor<WorkSession>(sortBy: [SortDescriptor(\WorkSession.startDate)]))
    }

    private func breakStore() -> (store: BreakStore, directory: URL) {
        let directory: URL = FileManager.default.temporaryDirectory.appendingPathComponent("PLTBreaks-\(UUID().uuidString)")
        return (BreakStore(file: JSONFileStore<[BreakRecord]>(fileName: "breaks.json", directory: directory)), directory)
    }

    func testSecondStartIsRefusedWithAMessage() throws {
        let context: ModelContext = try makeContext()
        var message: String? = "vide"
        SessionControls.start(activity: .work, place: nil, at: Date(), context: context, undo: nil, report: { message = $0 })
        XCTAssertNil(message)
        SessionControls.start(activity: .education, place: nil, at: Date(), context: context, undo: nil, report: { message = $0 })
        XCTAssertNotNil(message)
        XCTAssertEqual(try all(context).count, 1)
    }

    func testForgottenStopEndsAtTheChosenTimeAndUndoRestarts() throws {
        let context: ModelContext = try makeContext()
        let undo: UndoCenter = UndoCenter()
        let session: WorkSession = WorkSession(activity: .work, start: nov16(17, 56), source: .manual)
        context.insert(session)
        try context.save()
        SessionControls.stop(session, at: nov16(21, 0), context: context, undo: undo, report: { _ in })
        XCTAssertEqual(session.endDate, nov16(21, 0))
        undo.performUndo()
        XCTAssertNil(session.endDate)
    }

    func testDeleteThenUndoBringsTheSessionBack() throws {
        let context: ModelContext = try makeContext()
        let undo: UndoCenter = UndoCenter()
        let session: WorkSession = WorkSession(activity: .work, start: nov16(8, 0), end: nov16(12, 0), source: .manual, isConfirmed: true, note: "rush")
        let uid: UUID = session.uid
        context.insert(session)
        try context.save()
        SessionControls.delete(session, context: context, undo: undo)
        XCTAssertTrue(try all(context).isEmpty)
        undo.performUndo()
        let back: WorkSession = try XCTUnwrap(try all(context).first)
        XCTAssertEqual(back.uid, uid)
        XCTAssertEqual(back.endDate, nov16(12, 0))
        XCTAssertEqual(back.note, "rush")
    }

    /// « Juste passé » : la visite sort des heures, et « Annuler » la remet, toujours à confirmer.
    func testPassedByIsRemovedAndComesBackUnconfirmed() throws {
        let context: ModelContext = try makeContext()
        let undo: UndoCenter = UndoCenter()
        let session: WorkSession = WorkSession(activity: .work, start: nov16(18, 13), end: nov16(18, 21), source: .gps, isConfirmed: false)
        context.insert(session)
        try context.save()
        SessionControls.passedBy(session, context: context, undo: undo)
        XCTAssertTrue(try all(context).isEmpty)
        let said: [DetectionEvent] = try context.fetch(FetchDescriptor<DetectionEvent>())
        XCTAssertEqual(said.map { $0.kind }, [.passedBy])
        XCTAssertEqual(PassedByRules.seconds(inDetail: said.first?.detail ?? ""), 480)
        XCTAssertNil(session.modelContext, "la carte qui s'en va ne doit plus lire la session")
        undo.performUndo()
        let back: WorkSession = try XCTUnwrap(try all(context).first)
        XCTAssertFalse(back.isConfirmed)
        XCTAssertEqual(back.endDate, nov16(18, 21))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<DetectionEvent>()), 0, "annulé : l'app n'a rien appris")
    }

    /// Deux « Juste passé » au même endroit suffisent, jamais dans un autre lieu.
    func testTwoPassagesAreRememberedForThisPlaceOnly() throws {
        let context: ModelContext = try makeContext()
        let shop: Place = Place(name: "Magasin", type: .taf, latitude: 48.85, longitude: 2.35, radius: 120)
        context.insert(shop)
        for start in [nov16(18, 13), nov17(18, 13)] {
            XCTAssertNil(PassageMemory.limit(at: shop.uid, context: context, now: nov17(20, 0)))
            let visit: WorkSession = WorkSession(activity: .work, start: start, end: start.addingTimeInterval(480), place: shop, source: .gps, isConfirmed: false)
            context.insert(visit)
            try context.save()
            SessionControls.passedBy(visit, context: context, undo: nil)
        }
        XCTAssertEqual(PassageMemory.limit(at: shop.uid, context: context, now: nov17(20, 0)), 13 * 60)
        XCTAssertNil(PassageMemory.limit(at: UUID(), context: context, now: nov17(20, 0)))
        XCTAssertFalse(PassageMemory.hasPlanning(at: shop.uid, around: nov17(20, 0), context: context))
        // Des courses gardées au même endroit ne font pas oublier. Le planning d'un autre taf ne compte pas.
        context.insert(WorkSession(activity: .shopping, start: nov17(12, 0), end: nov17(12, 10), place: shop, source: .gps, isConfirmed: true))
        context.insert(PlannedShift(start: nov17(9, 0), end: nov17(12, 0), activity: .work, placeUID: UUID()))
        try context.save()
        XCTAssertEqual(PassageMemory.limit(at: shop.uid, context: context, now: nov17(20, 0)), 13 * 60)
        XCTAssertFalse(PassageMemory.hasPlanning(at: shop.uid, around: nov17(20, 0), context: context))
    }

    func testConfirmAllIsUndoneInOneGo() throws {
        let context: ModelContext = try makeContext()
        let undo: UndoCenter = UndoCenter()
        for day in [nov16(8, 0), nov17(8, 0)] {
            context.insert(WorkSession(activity: .work, start: day, end: day.addingTimeInterval(4 * 3600), source: .gps, isConfirmed: false))
        }
        try context.save()
        let sessions: [WorkSession] = try all(context)
        let batch: SessionConfirmBatch = try XCTUnwrap(SessionConfirmRules.batches(sessions.map { $0.pending }, base: .fullHours).first)
        SessionControls.confirmAll(batch, sessions: sessions, isRealChoice: false, context: context, undo: undo, report: { _ in })
        XCTAssertEqual(sessions.filter { $0.isConfirmed }.count, 2)
        undo.performUndo()
        XCTAssertEqual(sessions.filter { $0.isConfirmed }.count, 0)
    }

    // MARK: Pauses

    func testStopClosesTheBreakAtTheEndOfTheSession() throws {
        let isolated = breakStore()
        defer { try? FileManager.default.removeItem(at: isolated.directory) }
        let uid: UUID = UUID()
        try isolated.store.start(sessionUID: uid, now: nov16(10, 0))
        SessionBreaks.close(sessionUID: uid, at: nov16(12, 0), store: isolated.store)
        XCTAssertEqual(isolated.store.breaks(for: uid).map { $0.end }, [nov16(12, 0)])
    }

    func testBreakStartedAfterTheEndIsDropped() throws {
        let isolated = breakStore()
        defer { try? FileManager.default.removeItem(at: isolated.directory) }
        let uid: UUID = UUID()
        try isolated.store.start(sessionUID: uid, now: nov16(21, 30))
        SessionBreaks.closeFinished([SessionFact(id: uid, activity: .work, start: nov16(17, 56), end: nov16(21, 0))], store: isolated.store)
        XCTAssertTrue(isolated.store.breaks(for: uid).isEmpty)
    }

    func testBreakOfARunningSessionStaysOpen() throws {
        let isolated = breakStore()
        defer { try? FileManager.default.removeItem(at: isolated.directory) }
        let uid: UUID = UUID()
        try isolated.store.start(sessionUID: uid, now: nov16(10, 0))
        SessionBreaks.closeFinished([SessionFact(id: uid, activity: .work, start: nov16(8, 0), end: nil)], store: isolated.store)
        XCTAssertNotNil(isolated.store.runningBreak(for: uid))
    }
}
