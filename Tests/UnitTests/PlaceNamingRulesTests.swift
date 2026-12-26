import XCTest
@testable import PersonalLifeTracker

/// Quel nom proposer pour un lieu. Noms et adresses inventés.
final class PlaceNamingRulesTests: XCTestCase {
    private let address: String = "4 bis rue des Tilleuls, 94000 Villeneuve"
    private let bakery: PlaceVenue = PlaceVenue(name: "Boulangerie du Pont", type: .courses, meters: 12)
    private let school: PlaceVenue = PlaceVenue(name: "Lycée des Tilleuls", type: .cours, meters: 40)
    private let office: PlaceVenue = PlaceVenue(name: "Atelier Nord", type: nil, meters: 60)
    private let far: PlaceVenue = PlaceVenue(name: "Collège du Parc", type: .cours, meters: 110)

    func testNamesPutByTheAppAreGeneric() {
        for name in ["Taf", "taf 2", "Cours", "École", "Taf, 4 bis rue des Tilleuls", "Cours, rue des Tilleuls", "4 bis rue des Tilleuls", " "] {
            XCTAssertTrue(PlaceNamingRules.isGeneric(name, address: address), name)
        }
    }

    func testRealNamesAreLeftAlone() {
        for name in ["Supérette du Canal", "Domicile", "Maison", "Lycée des Tilleuls", "Taf de nuit", "Cours, bâtiment B", "Magasin 7 jours"] {
            XCTAssertFalse(PlaceNamingRules.isGeneric(name, address: address), name)
        }
    }

    func testWorkProposesTheEmployerThenTheNearestVenuesThenTheStreet() {
        let names: [String] = PlaceNamingRules.suggestions(type: .taf, current: "Taf", address: address, venues: [office, far, school, bakery],
                                                           employer: "Supérette du Canal", existing: ["Lycée des Tilleuls"])
        XCTAssertEqual(names, ["Supérette du Canal", "Boulangerie du Pont", "Atelier Nord", "Taf, rue des Tilleuls"])
    }

    /// Une école ne propose pas la boulangerie d'à côté.
    func testSchoolProposesSchoolsFirstAndNeverAShop() {
        let names: [String] = PlaceNamingRules.suggestions(type: .cours, address: "", venues: [bakery, office, school], employer: "Supérette du Canal", existing: [])
        XCTAssertEqual(names, ["Lycée des Tilleuls", "Atelier Nord"])
    }

    func testHomeNeverTakesTheNameOfAShop() {
        let names: [String] = PlaceNamingRules.suggestions(type: .domicile, current: "Domicile", address: address, venues: [bakery], employer: nil, existing: ["maison"])
        XCTAssertEqual(names, ["Chez moi", "Domicile, rue des Tilleuls"])
    }

    func testDefaultNameFitsTheChosenType() {
        XCTAssertEqual(PlaceNamingRules.defaultName(type: .cours, found: "Boulangerie du Pont", foundType: .courses, venues: [bakery, school, far], employer: nil),
                       "Lycée des Tilleuls")
        XCTAssertEqual(PlaceNamingRules.defaultName(type: .cours, found: "Boulangerie du Pont", foundType: .courses, venues: [bakery], employer: nil), "Cours")
        XCTAssertEqual(PlaceNamingRules.defaultName(type: .taf, found: "Boulangerie du Pont", foundType: .courses, venues: [bakery], employer: "Supérette du Canal"),
                       "Boulangerie du Pont")
        XCTAssertEqual(PlaceNamingRules.defaultName(type: .taf, found: nil, foundType: nil, venues: [], employer: "Supérette du Canal"), "Supérette du Canal")
        XCTAssertEqual(PlaceNamingRules.defaultName(type: .taf, found: nil, foundType: nil, venues: [], employer: " "), "Taf")
        XCTAssertEqual(PlaceNamingRules.defaultName(type: .domicile, found: "Boulangerie du Pont", foundType: .courses, venues: [bakery], employer: nil), "Domicile")
    }

    func testStreetNameDropsTheNumberAndTheCity() {
        XCTAssertEqual(PlaceNamingRules.streetName(address), "rue des Tilleuls")
        XCTAssertEqual(PlaceNamingRules.streetName("12 Avenue du Parc"), "avenue du Parc")
        XCTAssertNil(PlaceNamingRules.streetName("94000 Villeneuve"))
        XCTAssertNil(PlaceNamingRules.streetName(""))
    }
}
