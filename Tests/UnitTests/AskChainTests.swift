import XCTest
@testable import PersonalLifeTracker

final class AskChainTests: XCTestCase {
    private func after(_ previous: String?, _ typed: String) -> String { return AskChain.whole(typed, after: previous) }

    func testAnotherDaySameQuestion() {
        XCTAssertEqual(after("Combien je gagne samedi ?", "et dimanche ?"), "Combien je gagne dimanche ?")
        XCTAssertEqual(after("Je bosse à quelle heure demain ?", "Et samedi ?"), "Je bosse à quelle heure samedi ?")
        XCTAssertEqual(after("Combien j'ai bossé cette semaine ?", "et la semaine dernière"), "Combien j'ai bossé la semaine dernière ?")
        XCTAssertEqual(after("Combien j'ai bossé", "et hier ?"), "Combien j'ai bossé hier ?")
        XCTAssertEqual(after("Taf samedi 14h 18h", "et dimanche"), "Taf dimanche 14h 18h")
    }

    func testMonths() {
        XCTAssertEqual(after("Combien j'ai bossé en octobre ?", "et novembre ?"), "Combien j'ai bossé en novembre ?")
        XCTAssertEqual(after("Combien j'ai bossé en octobre ?", "et le mois d'avant ?"), "Combien j'ai bossé en septembre ?")
        XCTAssertEqual(after("Combien j'ai bossé en janvier ?", "et le mois d'avant ?"), "Combien j'ai bossé en décembre ?")
        XCTAssertEqual(after("Combien j'ai gagné ce mois-ci ?", "et le mois d'avant ?"), "Combien j'ai gagné le mois dernier ?")
    }

    func testAnotherPrice() {
        XCTAssertEqual(after("Combien d'heures pour 500 € ?", "et pour 800 € ?"), "Combien d'heures pour 800 € ?")
        XCTAssertEqual(after("Combien j'ai bossé hier ?", "et pour 800 € ?"), "et pour 800 € ?")
    }

    func testCountedAnotherWay() {
        XCTAssertEqual(after("Combien je gagne samedi ?", "et en net ?"), "Combien je gagne samedi en net ?")
        XCTAssertEqual(after("Combien je gagne ce mois-ci en brut ?", "et en net ?"), "Combien je gagne ce mois-ci en net ?")
        XCTAssertEqual(after("Combien je gagne ce mois-ci ?", "et par an ?"), "Combien je gagne par an ?")
        XCTAssertEqual(after("Combien je gagne par an ?", "et par semaine ?"), "Combien je gagne par semaine ?")
        XCTAssertEqual(after("J'ai droit au chômage ?", "et par mois ?"), "et par mois ?")
    }

    /// Une vraie question reste la sienne, et sans rien avant on ne devine pas.
    func testWholeQuestionsAreLeftAlone() {
        XCTAssertEqual(after(nil, "et dimanche ?"), "et dimanche ?")
        XCTAssertEqual(after("Combien je gagne samedi ?", "et je finis quand dimanche ?"), "et je finis quand dimanche ?")
        XCTAssertEqual(after("Combien je gagne samedi ?", "Dimanche"), "Dimanche")
        XCTAssertEqual(after("Combien je gagne samedi ?", "et samedi 14h 18h"), "et samedi 14h 18h")
    }

    func testWhatComesNext() {
        XCTAssertEqual(AskChain.next("Combien je gagne samedi ?"), "Et dimanche ?")
        XCTAssertEqual(AskChain.next("Combien j'ai bossé cette semaine ?"), "Et la semaine prochaine ?")
        XCTAssertEqual(AskChain.next("Combien j'ai bossé en janvier ?"), "Et en décembre ?")
        XCTAssertEqual(AskChain.next("Combien j'ai gagné ce mois-ci ?"), "Et le mois dernier ?")
        XCTAssertNil(AskChain.next("Je suis malade"))
        XCTAssertNil(AskChain.next("Grève demain"))
    }

    /// Chaque suite proposée se comprend, une fois recollée.
    func testNextIsAlwaysReadable() {
        for question in ["Combien je gagne samedi ?", "Je bosse aujourd'hui ?", "Combien j'ai bossé en mars ?", "Je bosse demain ?", "Combien d'heures cette semaine ?", "Combien j'ai gagné ce mois ?"] {
            guard let next = AskChain.next(question) else { return XCTFail(question) }
            XCTAssertNotEqual(AskChain.whole(next, after: question), next, question)
        }
    }
}
