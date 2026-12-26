import XCTest
@testable import PersonalLifeTracker

/// Les questions autour du taf : la loi pour les plus jeunes, l'inspection, l'embauche.
final class AskOutsideTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc
    private var now: Date { return cal.date(from: DateComponents(year: 2027, month: 1, day: 13, hour: 11)) ?? Date(timeIntervalSince1970: 0) }

    private func ask(_ text: String, trialEnd: Date? = nil) -> AskAnswer {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: now.addingTimeInterval(-60 * 86_400), end: nil, weeklyHours: 12, hourlyGross: 12.51)]
        return AskRules.answer(text, facts: facts, now: now, calendar: cal, money: { "\($0) €" })
    }

    func testTheTrialPeriodNeedsNoReason() {
        XCTAssertEqual(ask("mon employeur peut me virer pendant la période d'essai").text, "Oui, sans donner de raison, mais en te prévenant avant.")
        XCTAssertEqual(ask("mon patron peut me virer").text, "Il faut une vraie raison, et un entretien avant.")
        XCTAssertNotNil(ask("mon patron peut me virer pendant l'essai").source)
    }

    func testTheYoungestHaveTheirOwnRules() {
        XCTAssertEqual(ask("j'ai 16 ans je peux finir à 23h").text, "Non, pas après 22 h.")
        XCTAssertEqual(ask("j'ai 16 ans je peux finir à 21h").text, "Oui, jusqu'à 22 h.")
        XCTAssertEqual(ask("j'ai 15 ans je peux finir à 21h").text, "Non, pas après 20 h.")
        XCTAssertTrue(ask("le salaire à 16 ans").text.hasPrefix("Au moins 10,01"), ask("le salaire à 16 ans").text)
        XCTAssertTrue(ask("le smic à 17 ans").text.hasPrefix("Au moins 11,26"), ask("le smic à 17 ans").text)
        XCTAssertFalse(AskReading.isTold("j'ai 16 ans je peux finir à 23h"))
        XCTAssertTrue(AskReading.isTold("j'ai fini à 21h30 hier"))
    }

    func testLateTimeCostsThatTimeOnly() {
        XCTAssertEqual(ask("10 min de retard ça me coûte combien").text, "10 min : 2,09\u{00A0}€ brut, pas plus.")
        XCTAssertTrue(ask("combien me coûte une heure de retard").text.contains("12,51"))
    }

    func testTheRestBetweenTwoHours() {
        XCTAssertEqual(ask("je peux enchaîner 23h et 7h").text, "Non : 8 h de repos, il en faut 11.")
        XCTAssertEqual(ask("je peux enchaîner 20h et 9h").text, "Oui : 13 h de repos, il en faut 11.")
        XCTAssertTrue(ask("combien de temps je dors si je finis à 23h et commence à 7h").text.hasPrefix("8 h entre les deux"))
    }

    func testTheRestLeadsSomewhere() {
        XCTAssertTrue(ask("le numéro de l'inspection du travail").text.contains("0 806 000 126"))
        XCTAssertTrue(ask("je risque quoi si j'appelle l'inspection du travail").text.contains("pas te sanctionner"))
        XCTAssertTrue(ask("service civique payé combien").text.hasPrefix("619,83"))
        XCTAssertEqual(ask("que dire à un entretien").moduleID, "interview_prep")
        XCTAssertEqual(ask("je veux un job").moduleID, "job_hunt")
        XCTAssertEqual(ask("que mettre dans une lettre de motivation").moduleID, "experience_log")
        XCTAssertEqual(ask("combien d'impôt sur 500 euros").moduleID, "tax_threshold")
    }

    func testWhatChangesAtWorkFindsItsPlace() {
        XCTAssertEqual(JobSaying.hourly("mon nouveau taux est 13 euros"), 1300)
        XCTAssertEqual(JobSaying.hourly("mon taux passe a 13,20"), 1320)
        XCTAssertEqual(JobSaying.memo("le wifi du taf c'est motdepasse123"), "Le wifi du taf : motdepasse123")
        XCTAssertNil(JobSaying.memo("le wifi du taf c'est quoi"))
        XCTAssertEqual(ask("mon contrat passe à 15h").page, .employment)
        XCTAssertEqual(ask("je change de taf").moduleID, "leaving_job")
        XCTAssertEqual(ask("je veux économiser 200 euros pour mars").moduleID, "savings")
        XCTAssertEqual(ask("j'ai donné 20€ à Tom").moduleID, "debts")
    }

    func testGroceriesWithoutCommas() {
        func names(_ text: String) -> [String] { return Groceries.typed(text)?.map { $0.name } ?? [] }
        XCTAssertEqual(names("ajoute lait pain oeufs aux courses").count, 3)
        XCTAssertEqual(names("ajoute du pain aux courses").count, 1)
    }
}
