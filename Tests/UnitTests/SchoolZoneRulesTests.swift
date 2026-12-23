import XCTest
@testable import PersonalLifeTracker

final class SchoolZoneRulesTests: XCTestCase {
    func testZoneFromPostalCode() {
        XCTAssertEqual(SchoolZoneRules.zone(postalCode: "69003"), .a)
        XCTAssertEqual(SchoolZoneRules.zone(postalCode: "59000"), .b)
        XCTAssertEqual(SchoolZoneRules.zone(postalCode: "75011"), .c)
        XCTAssertEqual(SchoolZoneRules.zone(postalCode: "01000"), .a)
        XCTAssertNil(SchoolZoneRules.zone(postalCode: "20000"))
        XCTAssertNil(SchoolZoneRules.zone(postalCode: "97400"))
        XCTAssertNil(SchoolZoneRules.zone(postalCode: "7501"))
    }

    func testEveryMainlandDepartmentHasAZone() {
        let missing: [Int] = (1...95).filter { $0 != 20 && SchoolZoneRules.zone(postalCode: String(format: "%02d000", $0)) == nil }
        XCTAssertEqual(missing, [])
    }

    func testAddress() {
        XCTAssertEqual(SchoolZoneRules.zone(address: "12 rue des Tests, 44000 Nantes, France"), .b)
        XCTAssertEqual(SchoolZoneRules.zone(address: "10000 route de l'Essai, 33000 Bordeaux"), .a)
        XCTAssertNil(SchoolZoneRules.zone(address: "Près du parc"))
    }

    func testSchoolBeforeHome() {
        XCTAssertEqual(SchoolZoneRules.zone(schools: ["1 rue A, 31000 Toulouse"], homes: ["2 rue B, 33000 Bordeaux"]), .c)
        XCTAssertEqual(SchoolZoneRules.zone(schools: [""], homes: ["2 rue B, 33000 Bordeaux"]), .a)
        XCTAssertNil(SchoolZoneRules.zone(schools: ["1 rue A, 31000 Toulouse", "3 rue C, 33000 Bordeaux"], homes: ["33000 Bordeaux"]))
        XCTAssertNil(SchoolZoneRules.zone(schools: [], homes: []))
    }
}
