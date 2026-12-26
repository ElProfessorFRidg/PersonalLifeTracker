import XCTest
@testable import PersonalLifeTracker

final class ShiftPlaceRulesTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc
    private let shop: PlaceFact = PlaceFact(name: "Supérette", type: .taf)
    private let bakery: PlaceFact = PlaceFact(name: "Boulangerie", type: .taf)
    private let home: PlaceFact = PlaceFact(name: "Maison", type: .domicile)

    private func facts(_ places: [PlaceFact], shift: ShiftFact? = nil) -> AppFacts {
        var f: AppFacts = AppFacts()
        f.places = places
        f.shifts = [shift ?? ShiftFact(start: nov16(9, 0), end: nov16(12, 0))]
        return f
    }

    private func sessions(_ list: [(PlaceFact, Int)]) -> [SessionFact] {
        return list.enumerated().flatMap { (index: Int, item: (PlaceFact, Int)) -> [SessionFact] in
            (0..<item.1).map { (n: Int) -> SessionFact in
                let start: Date = nov16(9, 0).addingTimeInterval(TimeInterval(-(n * 2 + index + 1) * 86_400))
                return SessionFact(start: start, end: start.addingTimeInterval(3600), placeID: item.0.id)
            }
        }
    }

    func testTheOnlyWorkplaceIsUsed() {
        XCTAssertEqual(facts([home, shop]).withShiftPlaces(calendar: calendar).shifts.first?.placeID, shop.id)
        XCTAssertNil(facts([home]).withShiftPlaces(calendar: calendar).shifts.first?.placeID)
    }

    func testTwoWorkplacesNeedAContractOrAClearHabit() {
        var f: AppFacts = facts([shop, bakery])
        XCTAssertNil(f.withShiftPlaces(calendar: calendar).shifts.first?.placeID)
        f.sessions = sessions([(shop, 5), (bakery, 5)])
        XCTAssertNil(f.withShiftPlaces(calendar: calendar).shifts.first?.placeID)
        f.sessions = sessions([(shop, 9), (bakery, 1)])
        XCTAssertEqual(f.withShiftPlaces(calendar: calendar).shifts.first?.placeID, shop.id)
        f.contracts = [ContractFact(start: nov16(0, 0).addingTimeInterval(-86_400), placeIDs: [bakery.id])]
        XCTAssertEqual(f.withShiftPlaces(calendar: calendar).shifts.first?.placeID, bakery.id)
        // Le contrat est fini depuis hier : il ne dit plus rien.
        f.contracts = [ContractFact(start: nov16(0, 0).addingTimeInterval(-86_400 * 9), end: nov16(0, 0).addingTimeInterval(-86_400), placeIDs: [bakery.id])]
        XCTAssertEqual(f.withShiftPlaces(calendar: calendar).shifts.first?.placeID, shop.id)
    }

    func testAChosenPlaceAndOtherActivitiesStay() {
        let chosen: ShiftFact = ShiftFact(start: nov16(9, 0), end: nov16(12, 0), placeID: bakery.id)
        XCTAssertEqual(facts([shop, bakery], shift: chosen).withShiftPlaces(calendar: calendar).shifts.first?.placeID, bakery.id)
        let lesson: ShiftFact = ShiftFact(start: nov16(9, 0), end: nov16(12, 0), activity: .education)
        XCTAssertNil(facts([shop], shift: lesson).withShiftPlaces(calendar: calendar).shifts.first?.placeID)
    }
}
