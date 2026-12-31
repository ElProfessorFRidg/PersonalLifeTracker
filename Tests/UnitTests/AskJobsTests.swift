import XCTest
@testable import PersonalLifeTracker

/// Deux employeurs : chaque réponse prend les heures, le taux et le planning du bon.
final class AskJobsTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private let shop: UUID = UUID()
    private let bakery: UUID = UUID()
    private var now: Date { return makeDate(cal, 2027, 1, 13, 12, 0) }

    private func facts(bakeryEnd: Date? = nil) -> AppFacts {
        let first: PlaceFact = PlaceFact(name: "Monop", type: .taf)
        let second: PlaceFact = PlaceFact(name: "Boulangerie", type: .taf)
        var facts: AppFacts = AppFacts()
        facts.places = [first, second]
        facts.employers = [EmployerFact(id: shop, name: "Monop"), EmployerFact(id: bakery, name: "Boulangerie du Lac")]
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 10, 1, 0, 0), weeklyHours: 14, hourlyGross: 12, employerID: shop, employerName: "Monop", placeIDs: [first.id]),
                           ContractFact(start: makeDate(cal, 2026, 11, 1, 0, 0), end: bakeryEnd, weeklyHours: 8, hourlyGross: 15, employerID: bakery, employerName: "Boulangerie du Lac", placeIDs: [second.id])]
        facts.sessions = [SessionFact(start: makeDate(cal, 2027, 1, 5, 17, 0), end: makeDate(cal, 2027, 1, 5, 20, 0), placeID: first.id),
                          SessionFact(start: makeDate(cal, 2027, 1, 9, 7, 0), end: makeDate(cal, 2027, 1, 9, 12, 0), placeID: second.id)]
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 15, 17, 0), end: makeDate(cal, 2027, 1, 15, 21, 0), placeID: first.id, employerID: shop),
                        ShiftFact(start: makeDate(cal, 2027, 1, 16, 7, 0), end: makeDate(cal, 2027, 1, 16, 12, 0), placeID: second.id, employerID: bakery)]
        return facts
    }

    private func ask(_ question: String, _ facts: AppFacts) -> AskAnswer {
        return AskRules.answer(question, facts: facts, now: now, calendar: cal, money: { "\(Int($0)) €" })
    }

    func testANamedJobAnswersAlone() {
        XCTAssertEqual(ask("combien d'heures chez Monop ce mois-ci", facts()).text, "3 h de taf ce mois-ci.")
        XCTAssertEqual(ask("combien je gagne à la boulangerie ce mois-ci", facts()).text, "Environ 75 € brut ce mois-ci.")
        XCTAssertTrue(ask("je bosse quand à la boulangerie", facts()).text.contains("samedi 16 janvier"))
        XCTAssertTrue(ask("je bosse quand à la boulangerie", facts()).basis?.hasPrefix("Boulangerie du Lac.") == true)
    }

    /// Le total additionne deux taux : 3 h à 12 € et 5 h à 15 €.
    func testTheTotalUsesBothRates() {
        XCTAssertEqual(ask("combien je gagne ce mois-ci", facts()).text, "Environ 111 € brut ce mois-ci.")
        XCTAssertEqual(ask("c'est quoi mon taux horaire", facts()).text, "Monop : 12 € brut de l'heure.\nBoulangerie du Lac : 15 € brut de l'heure.")
    }

    func testOneJobStaysAsBefore() {
        let single: AppFacts = facts(bakeryEnd: makeDate(cal, 2027, 1, 10, 0, 0))
        XCTAssertTrue(AskJobs.split(single, now: now, calendar: cal).isEmpty)
        XCTAssertEqual(ask("c'est quoi mon taux horaire", single).text, "12 € brut de l'heure.")
    }
}
