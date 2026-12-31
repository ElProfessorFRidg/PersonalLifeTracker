import XCTest
@testable import PersonalLifeTracker

/// Passer de 10 à 20 heures par semaine, sans réécrire le passé. Mercredi 13 janvier 2027.
final class HoursChangeTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2027, 1, 13, 11, 0) }
    private var contract: ContractFact { return ContractFact(start: day(2026, 9, 1), weeklyHours: 10) }

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { return makeDate(cal, y, m, d, 0, 0) }
    private func read(_ text: String, _ one: ContractFact? = nil) -> HoursChange? { return HoursChange.read(text, contract: one ?? contract, now: now, calendar: cal) }
    private func check(_ text: String, _ hours: Double, _ from: Date, line: UInt = #line) {
        XCTAssertEqual(read(text), HoursChange(weeklyHours: hours, from: from), text, line: line)
    }

    func testTheHoursAndTheDay() {
        check("mon contrat passe à 20h", 20, day(2027, 1, 11))
        check("Je passe à 20h par semaine à partir de lundi", 20, day(2027, 1, 18))
        check("mon contrat passe à 15h30 par semaine à partir du 1er février", 15.5, day(2027, 2, 1))
        check("mon contrat passe de 10h à 20h le 1er mars", 20, day(2027, 3, 1))
        check("je suis passé à 24h par semaine depuis le 1er décembre", 24, day(2026, 12, 1))
        check("avenant à 24h dès le 01/02", 24, day(2027, 2, 1))
        check("j'ai signé un avenant à 20h", 20, day(2027, 1, 11))
        check("mes heures passent de 10 à 15h", 15, day(2027, 1, 11))
        check("je passe à temps plein en juillet", 35, day(2027, 7, 1))
        check("je repasse à 10h en septembre", 10, day(2027, 9, 1))
        check("on m'a augmenté à 25h par semaine", 25, day(2027, 1, 11))
        check("je passe à 35h la semaine prochaine", 35, day(2027, 1, 18))
        check("je passe à 28h le mois prochain", 28, day(2027, 2, 1))
        check("mon contrat est passé à 12h depuis septembre", 12, day(2026, 9, 1))
        // Avant le début du contrat : il est corrigé en entier.
        XCTAssertEqual(read("mon contrat est passé à 12h depuis janvier 2026")?.isWhole(contract, calendar: cal), true)
    }

    func testAnHourOfTheDayIsNotAWeek() {
        for text in ["je passe à 20h", "je passe à 18h chez Léa", "je suis à 20h", "mon contrat passe à 20h ?", "mon contrat finit le 28 février", "je passe à 14h demain", "je passe à 13€ de l'heure",
                     "mon contrat passe à 90h", "je suis passé à 20h hier", "contrat de travail"] {
            XCTAssertNil(read(text), text)
        }
        XCTAssertNil(HoursChange.read("mon contrat passe à 20h", contract: nil, now: now, calendar: cal))
    }

    func testAnEmptyOrNewContractIsSimplyFilled() {
        let empty: ContractFact = ContractFact(start: day(2026, 9, 1))
        XCTAssertEqual(read("mon contrat fait 12h par semaine", empty)?.from, day(2026, 9, 1))
        let fresh: ContractFact = ContractFact(start: day(2027, 1, 5), weeklyHours: 10)
        XCTAssertEqual(read("mon contrat fait 12h par semaine", fresh)?.isWhole(fresh, calendar: cal), true)
        XCTAssertEqual(read("mon contrat passe à 12h")?.isWhole(contract, calendar: cal), false)
        // Fini avant : rien à changer.
        let short: ContractFact = ContractFact(kind: .cdd, start: day(2026, 9, 1), end: day(2027, 1, 31), weeklyHours: 10)
        XCTAssertNil(read("mon contrat passe à 20h en mars", short))
    }

    func testTheTrialPeriodIsNotedInASentence() {
        func end(_ text: String, _ one: ContractFact? = nil) -> Date? { return HoursChange.trialEnd(text, contract: one ?? ContractFact(start: day(2027, 1, 4), weeklyHours: 10), now: now, calendar: cal) }
        XCTAssertEqual(end("ma période d'essai finit le 15 février"), day(2027, 2, 15))
        XCTAssertEqual(end("Fin de période d'essai le 3 mars"), day(2027, 3, 3))
        XCTAssertEqual(end("j'ai deux mois d'essai"), day(2027, 3, 3))
        XCTAssertEqual(end("ma période d'essai dure 2 semaines"), day(2027, 1, 17))
        XCTAssertEqual(end("période d'essai jusqu'au 31 janvier"), day(2027, 1, 31))
        XCTAssertEqual(end("je suis en période d'essai jusqu'au 28 février"), day(2027, 2, 28))
        for text in ["ma période d'essai finit quand", "ma période d'essai finit le 15 février ?", "ma période d'essai finit le 20 décembre", "j'ai fini ma période d'essai", "ma période d'essai se passe bien"] {
            XCTAssertNil(end(text), text)
        }
        XCTAssertNil(end("ma période d'essai finit le 15 février", ContractFact(kind: .cdd, start: day(2027, 1, 4), end: day(2027, 2, 1), weeklyHours: 10)))
    }
}
