import XCTest
@testable import PersonalLifeTracker

/// Midi et soir le même jour : la coupure, le repas, les pourboires, les extras, la nuit.
final class AskServiceTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { return makeDate(calendar, 2027, 1, day, hour, minute) }

    private func ask(_ question: String, hours: Double = 24, tips: [Tip] = []) -> AskAnswer {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(calendar, 2026, 9, 1, 0, 0), weeklyHours: hours, hourlyGross: 13)]
        facts.shifts = [ShiftFact(start: at(20, 11, 30), end: at(20, 15)), ShiftFact(start: at(20, 18, 30), end: at(20, 23)),
                        ShiftFact(start: at(21, 9), end: at(21, 12)), ShiftFact(start: at(21, 12, 30), end: at(21, 17)),
                        ShiftFact(start: at(22, 12), end: at(22, 14)), ShiftFact(start: at(22, 19), end: at(22, 23)),
                        ShiftFact(start: at(23, 22), end: at(24, 6))]
        return AskRules.answer(question, facts: facts, now: at(20, 10), calendar: calendar, purse: Purse(tips: tips)) { (value: Double) -> String in "\(Int(value)) €" }
    }

    func testTheGapBetweenTwoServices() {
        XCTAssertEqual(ask("J'ai combien de temps de coupure aujourd'hui ?").text, "3 h 30 aujourd'hui, de 15:00 à 18:30.")
        // Une demi-heure est une pause.
        XCTAssertEqual(ask("J'ai une coupure demain ?").text, "Pas de coupure demain.")
        XCTAssertEqual(ask("Combien de coupures cette semaine ?").text, "2 coupures cette semaine.")
        XCTAssertEqual(ask("C'est quoi une coupure ?").text, "Le trou entre tes deux services du même jour.")
    }

    func testTheRuleDependsOnTheContract() {
        XCTAssertTrue(ask("On peut me mettre deux coupures par jour ?").text.hasPrefix("À temps partiel"))
        XCTAssertTrue(ask("On peut me mettre deux coupures par jour ?", hours: 39).text.contains("11 h de repos"))
        XCTAssertTrue(ask("La coupure est payée ?").text.hasPrefix("Non"))
    }

    func testTips() {
        XCTAssertTrue(ask("Mon patron garde les pourboires").text.hasPrefix("Ils vont en entier"))
        XCTAssertTrue(ask("Mes pourboires sont imposés ?").text.contains("fin 2028"))
        let noted: [Tip] = [Tip(date: at(5, 22), cents: 1_200), Tip(date: at(12, 22), cents: 800), Tip(date: makeDate(calendar, 2026, 12, 12, 22, 0), cents: 5_000)]
        XCTAssertEqual(ask("Combien de pourboires ce mois-ci ?", tips: noted).text, "20 € ce mois-ci.")
        // La paie d'abord, les pourboires à côté : ils n'y sont pas.
        XCTAssertTrue(ask("Combien j'ai gagné ce mois-ci avec les pourboires ?", tips: noted).text.hasSuffix("de pourboires."))
        XCTAssertFalse(ask("Combien j'ai gagné ce mois-ci avec les pourboires ?", tips: noted).text.hasPrefix("20"))
        XCTAssertEqual(ask("Combien de pourboires le mois dernier ?", tips: noted).text.hasPrefix("50 €"), true)
    }

    /// Des questions simples qui tombaient à côté.
    func testPlainQuestionsLandWhereTheyShould() {
        XCTAssertEqual(ask("Mon total depuis le début").text, "Rien de noté pour l'instant.")
        XCTAssertTrue(ask("Net de 12,02").text.hasSuffix("net."))
        XCTAssertTrue(ask("Vacances de février quand").text.hasPrefix("Les dates de ta zone"))
        XCTAssertTrue(ask("Certificat de travail").text.hasPrefix("Ton taf te le donne"))
        XCTAssertTrue(ask("Je veux un CDI").text.hasPrefix("Demande-le"))
        XCTAssertTrue(ask("J'ai le droit de bosser combien en étant lycéen").text.contains("par semaine au plus"))
        XCTAssertTrue(ask("Mes congés payés à la fin").text.contains("te sont payés"))
        XCTAssertTrue(ask("J'ai assez pour une ps5 à 450").text.contains("de taf"))
    }

    func testANamedBreakIsNotTheNextOne() {
        let all: [SchoolBreak] = [SchoolBreak(id: "n", name: "Vacances de Noël", zone: "all", startDay: "2026-12-19", endDay: "2027-01-03"),
                                  SchoolBreak(id: "h", name: "Vacances d'hiver", zone: "A", startDay: "2027-02-13", endDay: "2027-02-28")]
        let now: Date = makeDate(calendar, 2026, 12, 28, 12, 0)
        func asked(_ text: String, _ zone: SchoolZone?) -> String? {
            return SchoolCalendarRules.asked(DonneesText.words(text), from: now, in: all, zone: zone, calendar: calendar)?.id
        }
        XCTAssertEqual(asked("c'est quand les vacances", .a), "n")
        XCTAssertEqual(asked("vacances de février quand", .a), "h")
        XCTAssertNil(asked("vacances de février quand", nil))
        XCTAssertNil(asked("les vacances d'été", .a))
    }

    func testMealsExtrasAndNights() {
        XCTAssertTrue(ask("Je suis nourri le midi ?").text.contains("un repas"))
        XCTAssertTrue(ask("Je suis en extra, j'ai droit à quoi ?").text.contains("10 %"))
        XCTAssertEqual(ask("Ma prochaine nuit").text, "Samedi 23 janvier, de 22:00 à 06:00.")
        XCTAssertTrue(ask("On me retire 30 min de pause que je prends pas").text.contains("elle se paie"))
    }
}
