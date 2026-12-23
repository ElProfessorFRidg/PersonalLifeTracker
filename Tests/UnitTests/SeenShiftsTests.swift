import SwiftData
import XCTest
@testable import PersonalLifeTracker

/// Le créneau où la position t'a vu devient une session, une seule fois, et jamais contre ta réponse.
@MainActor
final class SeenShiftsTests: XCTestCase {
    private let now: Date = nov17(12, 0)

    private func sync(_ context: ModelContext, defaults: UserDefaults, place: UUID) throws -> Int {
        let facts: AppFacts = try FactsBuilder.load(context: context, base: .exact)
        let visit: PlaceVisitObservation = PlaceVisitObservation(arrival: nov16(13, 52), departure: nov16(18, 7), accuracy: 30)
        return SeenShifts.sync(facts: facts, in: context, now: now, calendar: TestCalendar.utc, defaults: defaults,
                               visits: { (id: UUID) -> [PlaceVisitObservation] in id == place ? [visit] : [] }).count
    }

    func testSeenShiftIsLoggedOnceAndStaysDeleted() throws {
        let (defaults, name) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let context: ModelContext = ModelContext(try AppModelContainer.make(inMemory: true))
        let shop: Place = Place(name: "Épicerie", type: .taf, latitude: 48.85, longitude: 2.35, radius: 100, address: "")
        context.insert(shop)
        context.insert(PlannedShift(start: nov16(14, 0), end: nov16(18, 0), activity: .work, placeUID: shop.uid))
        try context.save()

        XCTAssertEqual(try sync(context, defaults: defaults, place: shop.uid), 1)
        let session: WorkSession = try XCTUnwrap(try context.fetch(FetchDescriptor<WorkSession>()).first)
        XCTAssertTrue(session.isConfirmed)
        XCTAssertEqual(session.source, .gps)
        XCTAssertEqual(session.startDate, nov16(13, 52))
        XCTAssertEqual(session.endDate, nov16(18, 7))
        XCTAssertEqual(try sync(context, defaults: defaults, place: shop.uid), 0)

        context.delete(session)
        try context.save()
        XCTAssertEqual(try sync(context, defaults: defaults, place: shop.uid), 0)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WorkSession>()).count, 0)
    }

    /// « Fait » puis « Annuler » avant tout passage de la synchro : la session ne revient pas.
    func testHandledShiftIsNotLogged() throws {
        let (defaults, name) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let context: ModelContext = ModelContext(try AppModelContainer.make(inMemory: true))
        let shop: Place = Place(name: "Épicerie", type: .taf, latitude: 48.85, longitude: 2.35, radius: 100, address: "")
        let shift: PlannedShift = PlannedShift(start: nov16(14, 0), end: nov16(18, 0), activity: .work, placeUID: shop.uid)
        context.insert(shop)
        context.insert(shift)
        try context.save()
        SeenShifts.markHandled([shift.uid], defaults: defaults)
        XCTAssertEqual(try sync(context, defaults: defaults, place: shop.uid), 0)
    }

    /// Le réglage « Confirmer seul quand ça suit le planning » coupe aussi ce rattrapage.
    func testSettingTurnsItOff() throws {
        let (defaults, name) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(false, forKey: PlannedConfirmation.enabledKey)
        let context: ModelContext = ModelContext(try AppModelContainer.make(inMemory: true))
        let shop: Place = Place(name: "Épicerie", type: .taf, latitude: 48.85, longitude: 2.35, radius: 100, address: "")
        context.insert(shop)
        context.insert(PlannedShift(start: nov16(14, 0), end: nov16(18, 0), activity: .work, placeUID: shop.uid))
        try context.save()
        XCTAssertEqual(try sync(context, defaults: defaults, place: shop.uid), 0)
    }
}
