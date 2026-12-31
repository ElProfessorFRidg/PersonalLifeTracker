import XCTest
@testable import PersonalLifeTracker

/// Alternance, intérim, bourse, allocations.
final class AskApprenticeTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func ask(_ question: String, contract: ContractFact? = nil, birth: Date? = nil) -> AskAnswer {
        var facts: AppFacts = AppFacts()
        facts.contracts = [contract].compactMap { $0 }
        // Lundi 11 janvier 2027 : entreprise. Lundi 18 : école. Lundi 25 : entreprise.
        for (monday, kind) in [(11, ActivityType.work), (18, ActivityType.education), (25, ActivityType.work)] {
            for day in monday..<(monday + 5) { facts.shifts.append(ShiftFact(start: makeDate(calendar, 2027, 1, day, 9, 0), end: makeDate(calendar, 2027, 1, day, 17, 0), activity: kind)) }
        }
        return AskRules.answer(question, facts: facts, now: makeDate(calendar, 2027, 1, 13, 18, 0), calendar: calendar, birth: birth) { (value: Double) -> String in "\(Int(value)) €" }
    }

    /// Le barème 2027 de l'article D6222-26, sur 12,51 € de l'heure.
    func testTheWageFollowsAgeAndYear() {
        XCTAssertEqual(ask("Combien gagne un apprenti de 18 ans ?").text, "Au moins 816\u{00A0}€ brut par mois à 18 ans, la 1re année.")
        XCTAssertEqual(ask("Salaire apprenti 3e année 19 ans").text, "Au moins 1\u{00A0}271\u{00A0}€ brut par mois à 19 ans, la 3e année.")
        XCTAssertTrue(ask("Combien gagne un apprenti ?").text.contains("27 %"))
        let own: ContractFact = ContractFact(kind: .apprentissage, start: makeDate(calendar, 2025, 9, 1, 0, 0), weeklyHours: 35)
        XCTAssertEqual(ask("Je suis apprenti, je gagne combien ?", contract: own, birth: makeDate(calendar, 2009, 6, 1, 0, 0)).text, "Au moins 740\u{00A0}€ brut par mois à 17 ans, la 2e année.")
    }

    func testSchoolOrFirm() {
        XCTAssertEqual(ask("La semaine prochaine c'est école ou entreprise ?").text, "École la semaine prochaine.")
        XCTAssertEqual(ask("Semaine école ou entreprise ?").text, "Entreprise cette semaine.")
        XCTAssertEqual(ask("Ma prochaine semaine en entreprise").text, "Celle du lundi 25 janvier.")
        XCTAssertEqual(ask("Prochaine semaine d'école").text, "Celle du lundi 18 janvier.")
    }

    func testTheRules() {
        XCTAssertTrue(ask("Les jours de CFA sont payés ?").text.hasPrefix("Oui"))
        XCTAssertTrue(ask("Un apprenti a combien de congés ?").text.contains("5 semaines"))
        XCTAssertTrue(ask("Je peux rompre mon contrat d'apprentissage ?").text.contains("45 premiers jours"))
        XCTAssertTrue(ask("Aide au permis apprenti").text.contains("n'existe plus"))
        XCTAssertTrue(ask("Un apprenti paye des cotisations ?").text.contains("949"))
        XCTAssertTrue(ask("Prime de fin de mission").text.contains("10 %"))
        XCTAssertTrue(ask("Je perds ma bourse si je travaille ?").text.hasPrefix("Non, tu gardes ta bourse"))
        XCTAssertTrue(ask("Mes parents touchent encore les allocs si je bosse ?").text.contains("1\u{00A0}162"))
    }
}
