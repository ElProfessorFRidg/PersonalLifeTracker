import XCTest
@testable import PersonalLifeTracker

/// Un objectif d'épargne dit en une phrase.
final class GoalWishTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2027, 1, 13, 11, 0) }
    private func read(_ line: String) -> GoalWish? { return GoalWish.read(line, now: now, calendar: cal) }

    func testGoals() {
        XCTAssertEqual(read("Objectif 500€ pour le permis"), GoalWish(name: "Permis", cents: 50_000, by: nil))
        XCTAssertEqual(read("objectif permis : 1 500 euros"), GoalWish(name: "Permis", cents: 150_000, by: nil))
        XCTAssertEqual(read("Je veux économiser 1000€ d'ici juin"), GoalWish(name: GoalWish.plainName, cents: 100_000, by: makeDate(cal, 2027, 6, 1, 0, 0)))
        XCTAssertEqual(read("je veux mettre 800 € de côté pour les vacances d'ici le 15 juillet"), GoalWish(name: "Vacances", cents: 80_000, by: makeDate(cal, 2027, 7, 15, 0, 0)))
        XCTAssertEqual(read("J'économise 300€ pour un vélo"), GoalWish(name: "Vélo", cents: 30_000, by: nil))
        XCTAssertEqual(read("j'aimerais mettre de côté 2k€ pour mon appart avant fin août"), GoalWish(name: "Appart", cents: 200_000, by: makeDate(cal, 2027, 8, 31, 0, 0)))
        XCTAssertEqual(read("je veux épargner 600 euros d'ici 6 mois")?.by, makeDate(cal, 2027, 7, 13, 0, 0))
        XCTAssertEqual(read("objectif 400€ avant janvier")?.by, makeDate(cal, 2028, 1, 1, 0, 0))
        XCTAssertEqual(read("objectif 1000€ pour cet été"), GoalWish(name: GoalWish.plainName, cents: 100_000, by: makeDate(cal, 2027, 6, 21, 0, 0)))
        XCTAssertEqual(read("objectif 200€ pour les cadeaux d'ici Noël"), GoalWish(name: "Cadeaux", cents: 20_000, by: makeDate(cal, 2027, 12, 24, 0, 0)))
        XCTAssertEqual(read("Je veux économiser pour acheter une PS5, 500€"), GoalWish(name: "PS5", cents: 50_000, by: nil))
    }

    func testWhatIsNotAGoal() {
        for line in ["objectif 25h par semaine", "objectif 12 en maths", "objectif 15", "je veux gagner 500€", "combien je dois économiser pour 500€", "je veux économiser 50€ par mois", "j'ai mis 50€ de côté",
                     "je mets 20€ de côté", "objectif d'ici juin", "je veux économiser", "objectif 500€ d'ici la rentrée", "je dois 20€ à Tom", "objectif 3 jours"] {
            XCTAssertNil(read(line), line)
        }
    }

    func testAMonthlyPace() {
        XCTAssertEqual(GoalWish.perMonth(100_000, by: makeDate(cal, 2027, 6, 1, 0, 0), now: now, calendar: cal), 20_000)
        XCTAssertEqual(GoalWish.perMonth(50_000, by: makeDate(cal, 2027, 1, 20, 0, 0), now: now, calendar: cal), 50_000)
        XCTAssertEqual(GoalWish.perMonth(10_000, by: makeDate(cal, 2027, 4, 13, 0, 0), now: now, calendar: cal), 3_400)
        XCTAssertNil(GoalWish.perMonth(50_000, by: nil, now: now, calendar: cal))
    }

    func testTheSearchReadsIt() {
        XCTAssertEqual(QuickWish.read("objectif 500€ pour le permis", categories: [], isRunning: false, now: now, calendar: cal), .goal(GoalWish(name: "Permis", cents: 50_000, by: nil)))
        XCTAssertEqual(QuickWish.read("je mets 20€ de côté pour le permis", categories: [], isRunning: false, now: now, calendar: cal), .saving(cents: 2000, goal: "le permis"))
    }
}
