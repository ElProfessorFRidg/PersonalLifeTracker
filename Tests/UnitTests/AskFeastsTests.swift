import XCTest
@testable import PersonalLifeTracker

final class AskFeastsTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(cal, 2027, 1, 13, 18, 0) }

    private func ask(_ text: String, _ facts: AppFacts = AppFacts()) -> AskAnswer {
        return AskRules.answer(text, facts: facts, now: now, calendar: cal) { "\($0)" }
    }

    /// Dates de 2027 : Pâques le 28 mars, Ascension le 6 mai, Pentecôte le 16 mai.
    func testNamedDays() {
        XCTAssertEqual(ask("C'est quand Noël ?").text, "Samedi 25 décembre, dans 346 jours.")
        XCTAssertTrue(ask("C'est quand Pâques ?").text.hasPrefix("Dimanche 28 mars"))
        XCTAssertTrue(ask("L'Ascension c'est quand ?").text.hasPrefix("Jeudi 6 mai"))
        XCTAssertTrue(ask("C'est quand la fête des mères ?").text.hasPrefix("Dimanche 30 mai"))
        XCTAssertTrue(ask("C'est quand la fête des pères ?").text.hasPrefix("Dimanche 20 juin"))
        XCTAssertTrue(ask("Saint-Valentin c'est quel jour ?").text.hasPrefix("Dimanche 14 février"))
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 2, 14, 14, 0), end: makeDate(cal, 2027, 2, 14, 18, 0), activity: .work)]
        XCTAssertNotNil(ask("La Saint-Valentin c'est quand ?", facts).basis)
    }

    /// En 2030 la Pentecôte tombe le 9 juin ; en 2026 le 24 mai ; en 2023 le 28 mai, la fête passe au 4 juin.
    func testMothersDayMovesForPentecost() {
        let early: AskAnswer = AskRules.answer("C'est quand la fête des mères ?", facts: AppFacts(), now: makeDate(cal, 2023, 5, 1, 10, 0), calendar: cal) { "\($0)" }
        XCTAssertTrue(early.text.hasPrefix("Dimanche 4 juin"), early.text)
    }

    func testBridgeCountAndClocks() {
        XCTAssertEqual(ask("C'est quand le prochain pont ?").text, "Ascension, jeudi 6 mai. Pose le vendredi 7 mai, ça fait 4 jours.")
        XCTAssertEqual(ask("Combien de jours fériés cette année ?").text, "11 en 2027, dont 7 du lundi au vendredi.")
        XCTAssertEqual(ask("On change d'heure quand ?").text, "Dimanche 28 mars, dans 74 jours.")
        XCTAssertEqual(ask("On change d'heure quand ?").basis, "Une heure de sommeil en moins.")
    }

    func testWorkQuestionsKeepTheirAnswer() {
        XCTAssertTrue(ask("Je bosse à Noël ?").text.contains("taf"))
        XCTAssertNotEqual(ask("C'est quand les vacances de Noël ?").moduleID, "holiday_outlook")
    }

    /// « Mon prochain cours », sans emploi du temps ; hier et la dernière session, avec des heures.
    func testNothingIsMisunderstood() {
        for one in ["C'est quoi mon prochain cours ?", "J'ai anglais demain ?"] { XCTAssertTrue(ask(one).text.hasPrefix("J'ai aucun cours"), one) }
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 12, 14, 0), end: makeDate(cal, 2027, 1, 12, 18, 0), placeID: nil)]
        XCTAssertEqual(ask("ma dernière session", facts).text, "Mardi 12 janvier, de 14:00 à 18:00.")
        XCTAssertEqual(ask("Qu'est-ce que j'avais hier ?", facts).text, ask("J'ai fait quoi hier ?", facts).text)
        XCTAssertTrue(ask("plus que combien", facts).understood)
    }

    /// Chaque férié de l'année a son dessin, et tous les dessins servent.
    func testEveryHolidayHasItsObject() {
        let names: [String] = [2026, 2027, 2030].flatMap { BilansStats.holidays(year: $0, calendar: cal).map { $0.name } }
        XCTAssertTrue(names.allSatisfy { FeastKind.named($0) != nil })
        XCTAssertEqual(Set(names.compactMap { FeastKind.named($0) }), Set(FeastKind.allCases).subtracting([.heart, .pumpkin, .bouquet]))
        XCTAssertNil(FeastKind.named("Jour férié"))
    }

    /// Le dessin de l'Accueil : le bon jour, et rien les autres jours.
    func testFeastOfTheDay() {
        func on(_ y: Int, _ m: Int, _ d: Int) -> FeastKind? { return FeastKind.today(makeDate(cal, y, m, d, 9, 30), calendar: cal) }
        XCTAssertEqual(on(2026, 12, 25), .tree)
        XCTAssertEqual(on(2027, 1, 1), .newYear)
        XCTAssertEqual(on(2027, 2, 14), .heart)
        XCTAssertEqual(on(2027, 3, 28), .easter)
        XCTAssertEqual(on(2027, 5, 6), .bridge)
        XCTAssertEqual(on(2027, 5, 30), .bouquet)
        XCTAssertEqual(on(2027, 6, 20), .bouquet)
        XCTAssertEqual(on(2027, 10, 31), .pumpkin)
        XCTAssertNil(on(2026, 12, 26))
        XCTAssertNil(on(2027, 1, 13))
    }

    func testAnswersCarryTheirDrawing() {
        XCTAssertEqual(ask("C'est quand Noël ?").feast, .tree)
        XCTAssertEqual(ask("Halloween c'est quand ?").feast, .pumpkin)
        XCTAssertEqual(ask("C'est quand le prochain pont ?").feast, .bridge)
        XCTAssertNil(ask("Combien j'ai bossé cette semaine ?").feast)
    }
}
