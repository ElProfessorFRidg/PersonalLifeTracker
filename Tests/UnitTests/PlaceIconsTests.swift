import XCTest
@testable import PersonalLifeTracker

/// Le pictogramme d'un lieu, tiré de son nom, de Plans ou de ton choix.
final class PlaceIconsTests: XCTestCase {
    private func named(_ name: String, _ type: PlaceType = .autre) -> String? {
        return PlaceIcons.named(name, type: type)?.id
    }

    func testARidingCentreGetsItsHorse() {
        XCTAssertEqual(named("Centre Equestre du Canal", .sport), "equitation")
        XCTAssertEqual(PlaceIcons.icon(chosen: nil, name: "Centre Equestre", type: .sport, seen: "muscu").id, "equitation")
    }

    func testEverydayNamesFindTheirDrawing() {
        let expected: [(String, PlaceType, String)] = [
            ("Basic-Fit République", .sport, "muscu"), ("Piscine Olympique", .sport, "piscine"), ("Gare du Nord", .autre, "gare"),
            ("Station de métro Bastille", .autre, "metro"), ("Aéroport d'Orly", .autre, "aeroport"), ("Bar de la Plage", .sortie, "bar"),
            ("McDonald's", .sortie, "fastfood"), ("O'Tacos", .sortie, "fastfood"), ("UGC Ciné Cité", .sortie, "cinema"), ("La Poste", .courses, "poste"),
            ("Hôtel de Ville", .autre, "mairie"), ("Boulangerie du Parc", .courses, "boulangerie"), ("Boulanger", .courses, "hightech"),
            ("H&M", .courses, "vetements"), ("Auto-école du Centre", .cours, "auto_ecole"), ("Restaurant de la Gare", .sortie, "restaurant"),
            ("CHU Purpan", .autre, "hopital"), ("Chez mes parents", .autre, "famille"), ("TotalEnergies", .courses, "essence")
        ]
        for (name, type, id) in expected { XCTAssertEqual(named(name, type), id, name) }
    }

    func testAWideWordGivesWayToAPreciseOne() {
        XCTAssertEqual(named("Club de tennis", .sport), "tennis")
        XCTAssertEqual(named("Parc Astérix", .sortie), "parc_attractions")
        XCTAssertEqual(named("Parc Monceau", .sortie), "parc")
        XCTAssertEqual(named("Stade de rugby", .sport), "rugby")
    }

    func testTheTypeSettlesADoubleMeaning() {
        XCTAssertEqual(named("Casino", .courses), "supermarche")
        XCTAssertEqual(named("Casino", .sortie), "casino")
    }

    /// « 4 rue de la Gare » est une adresse, pas une gare. Un prénom n'est pas une boutique.
    func testAddressesAndNamesSayNothing() {
        XCTAssertNil(named("4 rue de la Gare"))
        XCTAssertNil(named("Place du Marché"))
        XCTAssertNil(named("Paul"))
        XCTAssertNil(named(""))
    }

    /// Bosser dans un supermarché reste un taf, vivre rue du Stade reste une maison.
    func testWorkSchoolAndHomeKeepTheirOwn() {
        XCTAssertEqual(PlaceIcons.icon(chosen: nil, name: "Carrefour City", type: .taf, seen: "supermarche").id, "taf")
        XCTAssertEqual(PlaceIcons.icon(chosen: nil, name: "Gymnase", type: .domicile, seen: nil).id, "domicile")
        XCTAssertEqual(PlaceIcons.icon(chosen: nil, name: "Lycée Pasteur", type: .cours, seen: nil).id, "cours")
        let cart: PlaceIcon = PlaceIcons.icon(chosen: "supermarche", name: "Carrefour City", type: .taf, seen: nil)
        XCTAssertEqual(cart.id, "supermarche")
        XCTAssertEqual(PlaceIcons.family(cart, type: .taf), .taf)
    }

    func testPlansFillsInWhenTheNameSaysNothing() {
        XCTAssertEqual(PlaceIcons.plans("MKPOICategoryCafe")?.id, "cafe")
        XCTAssertNil(PlaceIcons.plans("MKPOICategoryInconnu"))
        XCTAssertEqual(PlaceIcons.icon(chosen: nil, name: "Le Repaire", type: .sortie, seen: "cafe").id, "cafe")
        XCTAssertEqual(PlaceIcons.icon(chosen: nil, name: "Le Repaire", type: .sortie, seen: nil).id, "fete")
    }

    func testTheTableIsClean() {
        XCTAssertEqual(Set(PlaceIcons.all.map { $0.id }).count, PlaceIcons.all.count)
        XCTAssertEqual(Set(PlaceIcons.all.map { $0.title }).count, PlaceIcons.all.count)
        for icon in PlaceIcons.all { XCTAssertFalse(icon.words.contains(""), icon.id) }
        XCTAssertEqual(Set(PlaceIcons.all.map { $0.family }), Set(PlaceIconFamily.allCases))
        for type in PlaceType.allCases { XCTAssertEqual(PlaceIcons.groups(search: "", type: type).reduce(0) { $0 + $1.icons.count }, PlaceIcons.all.count) }
    }

    func testEveryPlansCategoryLeadsToADrawing() {
        for raw in ["Airport", "Hospital", "Nightlife", "EVCharger", "PublicTransport", "Pharmacy", "RockClimbing", "Skating", "Winery", "FireStation"] {
            XCTAssertNotNil(PlaceIcons.plans("MKPOICategory" + raw), raw)
        }
    }

    /// Le dessin est blanc : chaque fond doit le laisser ressortir (3 pour 1 au moins).
    func testWhiteStandsOutOnEveryColour() {
        func channel(_ v: UInt32) -> Double {
            let c: Double = Double(v & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        for family in PlaceIconFamily.allCases {
            let hex: UInt32 = family.hex
            let light: Double = 0.2126 * channel(hex >> 16) + 0.7152 * channel(hex >> 8) + 0.0722 * channel(hex)
            XCTAssertGreaterThanOrEqual(1.05 / (light + 0.05), 3.5, family.rawValue)
        }
    }

    func testSearchFindsATitleOrABrand() {
        XCTAssertEqual(PlaceIcons.groups(search: "équi", type: .sport).first?.icons.first?.id, "equitation")
        XCTAssertEqual(PlaceIcons.groups(search: "ikea", type: .courses).flatMap { $0.icons }.map { $0.id }, ["meubles"])
        XCTAssertTrue(PlaceIcons.groups(search: "zzz", type: .autre).isEmpty)
        XCTAssertEqual(PlaceIcons.groups(search: "", type: .sport).first?.family, .sport)
    }

    func testYourChoiceIsKeptAndCanBeUndone() throws {
        let name: String = "place-icons-tests"
        let defaults: UserDefaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let uid: UUID = UUID()
        let store: PlaceIconStore = PlaceIconStore(defaults: defaults)
        store.remember(poi: "MKPOICategoryCafe", for: uid)
        XCTAssertEqual(store.icon(uid: uid, name: "Le Repaire", type: .sortie).id, "cafe")
        store.choose(PlaceIcons.icon(id: "billard"), for: uid)
        XCTAssertEqual(PlaceIconStore(defaults: defaults).icon(uid: uid, name: "Le Repaire", type: .sortie).id, "billard")
        XCTAssertEqual(store.automatic(uid: uid, name: "Le Repaire", type: .sortie).id, "cafe")
        store.choose(nil, for: uid)
        XCTAssertEqual(PlaceIconStore(defaults: defaults).icon(uid: uid, name: "Le Repaire", type: .sortie).id, "cafe")
    }
}
