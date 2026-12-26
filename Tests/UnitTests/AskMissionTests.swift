import XCTest
@testable import PersonalLifeTracker

/// Intérim, stage, froid et chaleur : ce que « Demande-moi » répond, et ce qu'il laisse aux autres réponses.
final class AskMissionTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2027, 1, 13, 12, 0) }
    private let depot: PlaceFact = PlaceFact(name: "Entrepôt", type: .taf, latitude: 48.9, longitude: 2.35)

    private func ask(_ question: String, _ contracts: [ContractFact] = [], birth: Date? = nil) -> AskAnswer {
        let slots: [ShiftFact] = [16, 23].map { ShiftFact(start: makeDate(cal, 2027, 1, $0, 14, 0), end: makeDate(cal, 2027, 1, $0, 18, 0), placeID: depot.id) }
        return AskRules.answer(question, facts: AppFacts(places: [depot], shifts: slots, contracts: contracts), now: now, calendar: cal, birth: birth, money: { "\(Int($0)) €" })
    }

    private func mission(_ from: Int, _ to: Int) -> ContractFact {
        return ContractFact(kind: .interim, start: makeDate(cal, 2027, 1, from, 0, 0), end: makeDate(cal, 2027, 1, to, 0, 0), weeklyHours: 35, placeIDs: [depot.id])
    }

    func testTheMissionYouHave() {
        XCTAssertEqual(ask("ma mission finit quand", [mission(11, 22)]).text, "Vendredi 22 janvier.")
        XCTAssertEqual(ask("ma mission finit quand", [mission(11, 22)]).basis, "Ta mission chez Entrepôt")
        XCTAssertTrue(ask("ma mission finit quand").text.hasPrefix("Pas de fin"))
        XCTAssertEqual(ask("quelle est ma prochaine mission", [mission(4, 8), mission(18, 22)]).text, "Lundi 18 janvier.")
        XCTAssertTrue(ask("la période d'essai de ma mission", [mission(1, 31)]).text.hasPrefix("2 jours"))
        XCTAssertTrue(ask("je peux refuser une mission").text.contains("pas signé"))
        XCTAssertTrue(ask("on peut renouveler ma mission combien de fois").text.hasPrefix("Deux fois"))
        XCTAssertTrue(ask("prime de fin de mission combien").text.contains("10 %"))
    }

    func testLegalHours() {
        XCTAssertTrue(ask("je bosse 52h cette semaine c'est légal").text.hasPrefix("Non, 48 h"))
        XCTAssertTrue(ask("je bosse 48h cette semaine c'est légal").text.hasPrefix("Oui"))
        XCTAssertTrue(ask("il peut me faire bosser 9h par jour, il a le droit ?", birth: makeDate(cal, 2010, 5, 1, 0, 0)).text.hasPrefix("Non, 8 h"))
    }

    func testColdHeatAndInternship() {
        XCTAssertTrue(ask("j'ai froid au taf").text.contains("chauffer"))
        XCTAssertTrue(ask("il fait trop chaud au taf").text.contains("eau fraîche"))
        XCTAssertFalse(ask("je bosse en chambre froide au taf").text.contains("chauffer"))
        XCTAssertTrue(ask("le stage est imposable").text.hasPrefix("Non"))
        XCTAssertTrue(ask("mon stage est payé combien").text.contains("de l'heure"))
    }

    func testDaysBeforeAMonth() {
        XCTAssertEqual(ask("combien il me reste de samedis avant mars").text, "7 samedis avant mars.")
        XCTAssertEqual(ask("combien il me reste de samedis avant mars").basis, "Dont 2 au taf dans ton planning")
        XCTAssertEqual(ask("combien de dimanches jusqu'en février").text, "3 dimanches avant février.")
    }
}
