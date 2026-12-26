import SwiftData
import XCTest
@testable import PersonalLifeTracker

/// Le même parcours sur la vraie base : ajouter, modifier, supprimer, annuler.
@MainActor
final class PastPlanningTests: XCTestCase {
    private let now: Date = nov17(12, 0)
    /// Mémoire vide à chaque test, jamais celle de l'app.
    private let defaults: UserDefaults = {
        let name: String = "tests.pastPlanning"
        UserDefaults.standard.removePersistentDomain(forName: name)
        return UserDefaults(suiteName: name) ?? UserDefaults.standard
    }()

    private func sessions(_ context: ModelContext) throws -> [WorkSession] {
        return try context.fetch(FetchDescriptor<WorkSession>())
    }

    @discardableResult
    private func sync(_ context: ModelContext, drops: Bool = false) -> Set<UUID> {
        return PastPlanning.sync(in: context, dropsOrphans: drops, now: now, calendar: TestCalendar.utc, defaults: defaults)
    }

    func testPastShiftBecomesAConfirmedSessionAndFollowsTheShift() throws {
        let context: ModelContext = ModelContext(try AppModelContainer.make(inMemory: true))
        let shift: PlannedShift = PlannedShift(start: nov16(7, 0), end: nov16(11, 30), activity: .work)
        shift.createdAt = now
        context.insert(shift)
        try context.save()

        XCTAssertEqual(sync(context), [shift.uid])
        let session: WorkSession = try XCTUnwrap(sessions(context).first)
        XCTAssertEqual(session.source, .planning)
        XCTAssertTrue(session.isConfirmed)
        // 11 h 30 prévu reste 11 h 30, même en heures pleines : rien à choisir.
        let kept = SessionDurations.retained(base: .fullHours, start: session.startDate, end: nov16(11, 30), chosenStart: session.chosenStart,
                                             chosenEnd: session.chosenEnd, calendar: TestCalendar.utc)
        XCTAssertEqual(kept.seconds, 270 * 60)
        XCTAssertFalse(kept.isProvisional)
        XCTAssertTrue(sync(context).isEmpty)
        XCTAssertEqual(try sessions(context).count, 1)

        shift.end = nov16(12, 0)
        try context.save()
        sync(context)
        XCTAssertEqual(try sessions(context).map { $0.endDate }, [nov16(12, 0)])

        context.delete(shift)
        try context.save()
        sync(context, drops: true)
        XCTAssertTrue(try sessions(context).isEmpty)
    }

    func testSessionWithANoteStaysWhenTheShiftGoes() throws {
        let context: ModelContext = ModelContext(try AppModelContainer.make(inMemory: true))
        let shift: PlannedShift = PlannedShift(start: nov16(7, 0), end: nov16(11, 0), activity: .work)
        shift.createdAt = now
        context.insert(shift)
        try context.save()
        sync(context)
        try XCTUnwrap(sessions(context).first).note = "Inventaire"
        context.delete(shift)
        try context.save()
        sync(context, drops: true)
        XCTAssertEqual(try sessions(context).map { $0.note }, ["Inventaire"])
    }

    // MARK: Lieu

    /// Contrat relié au magasin, planning en photo sans lieu.
    private func shiftWithoutPlace(_ context: ModelContext) throws -> (shift: PlannedShift, shop: Place) {
        let shop: Place = Place(name: "Magasin", type: .taf, latitude: 48.85, longitude: 2.35)
        let contract: Contract = Contract(kind: .cdi, startDate: makeDate(TestCalendar.utc, 2026, 9, 1, 0, 0), endDate: nil, weeklyHours: 13, employer: nil)
        let shift: PlannedShift = PlannedShift(start: nov16(7, 0), end: nov16(11, 0), activity: .work)
        shift.createdAt = now
        context.insert(shop)
        context.insert(contract)
        contract.placeUIDs = [shop.uid]
        context.insert(shift)
        try context.save()
        return (shift, shop)
    }

    /// Sans lieu, ces heures comptaient dans Mon contrat mais pas dans la paie.
    func testShiftWithoutPlaceTakesTheOneOfTheContract() throws {
        let context: ModelContext = ModelContext(try AppModelContainer.make(inMemory: true))
        let made = try shiftWithoutPlace(context)
        sync(context)
        XCTAssertEqual(try sessions(context).map { $0.place?.uid }, [made.shop.uid])
        sync(context)
        XCTAssertEqual(try sessions(context).count, 1)
    }

    func testADeletedSessionNeverComesBackWithAPlace() throws {
        let context: ModelContext = ModelContext(try AppModelContainer.make(inMemory: true))
        let shift: PlannedShift = PlannedShift(start: nov16(7, 0), end: nov16(11, 0), activity: .work)
        shift.createdAt = now
        context.insert(shift)
        try context.save()
        sync(context)
        context.delete(try XCTUnwrap(sessions(context).first))
        try context.save()
        // Le contrat et son lieu arrivent après.
        let shop: Place = Place(name: "Magasin", type: .taf, latitude: 48.85, longitude: 2.35)
        let contract: Contract = Contract(kind: .cdi, startDate: makeDate(TestCalendar.utc, 2026, 9, 1, 0, 0), endDate: nil, weeklyHours: 13, employer: nil)
        context.insert(shop)
        context.insert(contract)
        contract.placeUIDs = [shop.uid]
        try context.save()
        sync(context)
        XCTAssertTrue(try sessions(context).isEmpty)
    }
}
