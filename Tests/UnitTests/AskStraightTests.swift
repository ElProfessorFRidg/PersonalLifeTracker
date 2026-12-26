import XCTest
@testable import PersonalLifeTracker

/// La fin du contrat, la pause du jour, deux choses à la même heure. Mercredi 13 janvier 2027, midi.
final class AskStraightTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func at(_ month: Int, _ day: Int, _ hour: Int) -> Date { return makeDate(calendar, 2027, month, day, hour, 0) }

    private func ask(_ question: String, ends: Date? = nil, today: Bool = false) -> AskAnswer {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(calendar, 2026, 11, 1, 0, 0), end: ends, weeklyHours: 10, hourlyGross: 12)]
        facts.shifts = [ShiftFact(start: at(1, 16, 14), end: at(1, 16, 18), activity: .work), ShiftFact(start: at(1, 19, 14), end: at(1, 19, 18), activity: .work),
                        ShiftFact(start: at(1, 19, 16), end: at(1, 19, 17), activity: .education), ShiftFact(start: at(1, 16, 8), end: at(1, 16, 10), activity: .education)]
        if today { facts.shifts.append(ShiftFact(start: at(1, 13, 11), end: at(1, 13, 20), activity: .work)) }
        facts.sessions = [SessionFact(activity: .work, start: at(1, 12, 9), end: at(1, 12, 17), unpaid: [BreakInterval(start: at(1, 12, 12), end: at(1, 12, 13))])]
        return AskRules.answer(question, facts: facts, now: at(1, 13, 12), calendar: calendar) { (value: Double) -> String in "\(Int(value.rounded())) €" }
    }

    func testUntilTheEndOfTheContract() {
        XCTAssertEqual(ask("combien d'heures il me reste avant la fin du contrat").text, "Ton contrat n'a pas de fin notée.")
        XCTAssertEqual(ask("il reste combien d'heures avant la fin du contrat", ends: at(1, 31, 0)).text, "2 semaines, et 8 h de taf notées.")
        XCTAssertEqual(ask("combien de jours avant la fin de mon cdd", ends: at(1, 15, 0)).text, "2 jours, jusqu'au vendredi 15 janvier.")
    }

    func testBreaks() {
        XCTAssertEqual(ask("quand est-ce que je peux prendre ma pause", today: true).text, "Aujourd'hui, avant 17:00.")
        XCTAssertEqual(ask("à quelle heure j'ai pris ma pause hier").text, "Hier, de 12:00 à 13:00.")
        XCTAssertEqual(ask("j'ai droit à combien de pause pour 6h").text, "20 minutes au moins, dès 6 h de taf.")
    }

    func testTwoThingsAtOnce() {
        XCTAssertEqual(ask("j'ai cours et taf en même temps mardi ?").text, "Oui, mardi 19 janvier de 16:00 à 17:00.")
        XCTAssertEqual(ask("j'ai cours et taf en même temps samedi ?").text, "Non, rien ne se chevauche samedi 16 janvier.")
    }

    func testPayQuestions() {
        XCTAssertEqual(ask("c'est normal que je sois payé le 10").text, "Oui, tant que c'est la même date chaque mois.")
        XCTAssertEqual(ask("ils ont pas le droit de me payer le 15").text, "Si, tant que c'est la même date chaque mois.")
        XCTAssertEqual(ask("ils m'ont enlevé une heure sur ma paie").message, .pay)
        XCTAssertEqual(ask("je gagne combien par heure en vrai avec les trajets").moduleID, "true_hourly_rate")
        XCTAssertEqual(ask("je peux m'acheter des baskets à 120").text.hasPrefix("120 €, c'est"), true)
    }

    func testElsewhere() {
        XCTAssertEqual(ask("je peux travailler dans un autre magasin en même temps").moduleID, "age_rules")
        XCTAssertEqual(ask("j'arrive à quelle heure chez moi ce soir", today: true).text, "Tu finis à 20:00, puis le trajet.")
        XCTAssertEqual(ask("le wifi de la salle de pause c'est quoi").moduleID, "place_memos")
    }
}
