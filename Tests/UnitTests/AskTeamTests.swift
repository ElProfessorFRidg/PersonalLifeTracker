import XCTest
@testable import PersonalLifeTracker

/// « Avec qui je bosse samedi ? » Mercredi 23 décembre 2026, prénoms inventés.
final class AskTeamTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func at(_ day: Int, _ hour: Int) -> Date { return makeDate(cal, 2026, 12, day, hour, 0) }

    private var team: [EchMember] {
        let monday: Date = at(21, 0)
        return [EchMember(name: "Karim", slots: [EchTeamSlot(start: at(26, 9), end: at(26, 13))], weeks: [monday]),
                EchMember(name: "Zoé D.", slots: [EchTeamSlot(start: at(26, 14), end: at(26, 20)), EchTeamSlot(start: at(24, 9), end: at(24, 12))], weeks: [monday]),
                EchMember(name: "Nolan", slots: [EchTeamSlot(start: at(24, 14), end: at(24, 18))], weeks: [monday])]
    }

    private func ask(_ question: String, team: [EchMember]? = nil) -> String {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: at(26, 10), end: at(26, 18))]
        return AskRules.answer(question, facts: facts, now: at(23, 9), calendar: cal, team: team ?? self.team, money: { "\($0)" }).text
    }

    func testWhoWithYou() {
        XCTAssertEqual(ask("Avec qui je bosse samedi ?"), "Avec Karim, Zoé D., samedi 26 décembre, 10:00 à 18:00.")
        XCTAssertEqual(ask("je bosse avec qui la prochaine fois"), "Avec Karim, Zoé D., samedi 26 décembre, 10:00 à 18:00.")
        XCTAssertEqual(ask("avec qui je bosse demain"), "Tu bosses pas jeudi 24 décembre.")
    }

    func testWhoIsThere() {
        XCTAssertEqual(ask("Qui bosse demain ?"), "Jeudi 24 décembre\nZoé D. : 09:00 à 12:00\nNolan : 14:00 à 18:00")
        XCTAssertEqual(ask("il bosse quand Karim"), "Karim\nSamedi 26 décembre, 09:00 à 13:00")
    }

    func testWhoCanReplace() {
        XCTAssertEqual(ask("Qui peut me remplacer samedi ?"), "Pas prévus samedi 26 décembre : Nolan.")
    }

    func testOtherQuestionsAreUntouched() {
        XCTAssertEqual(ask("Je bosse quand ?", team: []), ask("Je bosse quand ?"))
        XCTAssertEqual(ask("avec qui je bosse samedi", team: []), "Je connais pas encore ton équipe.")
    }
}
