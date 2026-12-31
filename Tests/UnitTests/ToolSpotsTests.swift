import XCTest
@testable import PersonalLifeTracker

/// Les fonctions posées dans les écrans existent, s'ouvrent, et ne s'allument pas toutes seules quand elles ont un effet.
@MainActor
final class ToolSpotsTests: XCTestCase {
    func testEveryPlacedToolExistsAndOpens() {
        for spot in ToolSpot.allCases {
            let ids: [String] = spot.toolIDs
            XCTAssertFalse(ids.isEmpty)
            XCTAssertLessThanOrEqual(ids.count, 4, "au-delà, c'est le rôle d'Outils")
            XCTAssertEqual(Set(ids).count, ids.count)
            for id in ids {
                XCTAssertEqual(ModuleRegistry.definition(for: id)?.isAvailable, true, id)
                XCTAssertTrue(ModuleScreens.hasScreen(id), id)
            }
        }
    }

    func testToolsThatRingKeepTheirSwitch() {
        for id in ModulePermissions.reminderIDs where ModuleRegistry.definition(for: id)?.defaultOn == false {
            XCTAssertTrue(ToolSpots.switched.contains(id), id)
        }
        XCTAssertTrue(ToolSpots.switched.contains(WakeAlarmService.moduleID))
        XCTAssertTrue(ToolSpots.switched.isDisjoint(with: ModuleRegistry.recommendedIDs))
        for id in ToolSpots.switched { XCTAssertNotNil(ModuleRegistry.definition(for: id), id) }
    }
}
