import XCTest
@testable import PersonalLifeTracker

/// Un contact, un collègue ou une candidature dits en une phrase.
final class PersonWishTests: XCTestCase {
    func testContacts() {
        XCTAssertEqual(PersonWish.read("Mon chef s'appelle Karim"), .contact(name: "Karim", phone: "", role: "Responsable"))
        XCTAssertEqual(PersonWish.read("ma manager s’appelle léa"), .contact(name: "Léa", phone: "", role: "Responsable"))
        XCTAssertEqual(PersonWish.read("Ma collègue c'est Inès Martin, 0612345678"), .contact(name: "Inès Martin", phone: "06 12 34 56 78", role: "Collègue"))
        XCTAssertEqual(PersonWish.read("Le numéro de mon chef c'est 06.12.34.56.78"), .contact(name: "", phone: "06 12 34 56 78", role: "Responsable"))
        XCTAssertEqual(PersonWish.read("Numéro de Karim : +33 6 12 34 56 78"), .contact(name: "Karim", phone: "06 12 34 56 78", role: "Collègue"))
        XCTAssertEqual(PersonWish.read("Karim 06 12 34 56 78"), .contact(name: "Karim", phone: "06 12 34 56 78", role: "Collègue"))
        XCTAssertEqual(PersonWish.read("le tel du taf 0123456789"), .contact(name: "Le taf", phone: "01 23 45 67 89", role: "Autre"))
        for line in ["Mon chef s'appelle comment", "Mon chef est malade", "mon chef est pas là", "Mon chef est Samedi", "le numéro de mon chef ?", "Karim 12h 18h", "mon chef veut que je vienne"] {
            XCTAssertNil(PersonWish.read(line), line)
        }
    }

    func testTeammatesAndApplications() {
        XCTAssertEqual(PersonWish.read("ajoute Tom à l'équipe"), .teammate("Tom"))
        XCTAssertEqual(PersonWish.read("Léa bosse avec moi"), .teammate("Léa"))
        XCTAssertEqual(PersonWish.read("Sofiane est mon nouveau collègue"), .teammate("Sofiane"))
        XCTAssertNil(PersonWish.read("Léa bosse avec moi samedi"))
        XCTAssertNil(PersonWish.read("qui bosse avec moi"))
        XCTAssertEqual(PersonWish.read("J'ai postulé chez Fnac"), .applied("Fnac", daysAgo: 0))
        XCTAssertEqual(PersonWish.read("j'ai postulé à la boulangerie hier"), .applied("Boulangerie", daysAgo: 1))
        XCTAssertEqual(PersonWish.read("CV déposé chez zara"), .applied("Zara", daysAgo: 0))
        for line in ["j'ai postulé", "candidature spontanée", "j'ai postulé à un job", "j'ai envoyé mon cv", "candidature envoyée"] { XCTAssertNil(PersonWish.read(line), line) }
    }

    func testAContactIsNeverDoubled() {
        let first: [CTContact] = PersonWish.adding([], name: "", phone: "06 12 34 56 78", role: "Responsable", employerID: nil)
        XCTAssertEqual(first.map { $0.name }, ["Responsable"])
        let named: [CTContact] = PersonWish.adding(first, name: "Karim", phone: "", role: "Responsable", employerID: nil)
        XCTAssertEqual(named.map { "\($0.name) \($0.phone)" }, ["Karim 06 12 34 56 78"])
        let moved: [CTContact] = PersonWish.adding(named, name: "karim", phone: "07 00 00 00 00", role: "Collègue", employerID: nil)
        XCTAssertEqual(moved.count, 1)
        XCTAssertEqual(PersonWish.adding(named, name: "Léa", phone: "", role: "Responsable", employerID: nil).count, 2)
    }

    func testTheSearchReadsThem() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        func read(_ line: String) -> QuickWish? { return QuickWish.read(line, categories: ["Repas", "Parking"], isRunning: false, now: now, calendar: cal) }
        XCTAssertEqual(read("mon chef s'appelle Karim"), .person(.contact(name: "Karim", phone: "", role: "Responsable")))
        XCTAssertEqual(read("j'ai payé 12€ de parking"), .expense(cents: 1200, category: "Parking"))
    }

    func testNoteThatKeepsItsMeaning() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        func read(_ line: String) -> AskReading { return AskReading.read(line, facts: AppFacts(), categories: [], subjects: [], now: now, calendar: cal) }
        XCTAssertEqual(read("note que Karim me doit 2h"), .wish(.memo("Karim me doit 2h")))
        XCTAssertEqual(read("retiens que la clé est sous le comptoir"), .wish(.memo("La clé est sous le comptoir")))
        guard case .wish(.grades(let grades)) = read("note que j'ai eu 12 en maths") else { return XCTFail("une note se note") }
        XCTAssertEqual(grades.map { $0.value }, [1200])
        guard case .correction = read("note que j'ai bossé hier de 14h à 18h") else { return XCTFail("une correction reste une correction") }
    }
}
