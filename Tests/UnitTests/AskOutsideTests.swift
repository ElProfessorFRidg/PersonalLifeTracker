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

    func testDaysToComeAreNamedShort() {
        XCTAssertEqual(BigDays.title("J'ai un examen"), "Examen")
        XCTAssertEqual(BigDays.title("Il y a une réunion"), "Réunion")
        XCTAssertEqual(BigDays.title("Mon permis c'est"), "Mon permis")
        XCTAssertEqual(BigDays.title("unique concert"), "Unique concert")
        XCTAssertEqual(ask("quel temps pour aller au taf").moduleID, "travel_calibration")
        XCTAssertTrue(ask("je suis étudiant étranger combien d'heures").text.contains("964 h"))
    }

    /// « Le 1er janvier » dit quinze jours après parle de celui qui vient de passer.
    func testANearPastDayIsNotNextYears() {
        let calendar: Calendar = TestCalendar.paris
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(calendar, 2027, 1, 16, 10, 0), end: makeDate(calendar, 2027, 1, 16, 18, 0))]
        let past: AskAnswer = AskRules.answer("je bosse le 1er janvier ?", facts: facts, now: now, calendar: calendar, money: { "\($0)" })
        XCTAssertEqual(past.text, "Rien de noté en taf vendredi 1er janvier.")
        XCTAssertEqual(AskRules.farYear(makeDate(calendar, 2028, 1, 1, 0, 0), now: now, calendar: calendar), " 2028")
        XCTAssertEqual(AskRules.farYear(makeDate(calendar, 2027, 2, 1, 0, 0), now: now, calendar: calendar), "")
    }

    func testTheSameThingSaidAnotherWay() {
        XCTAssertEqual(QuickTyping.fixed("mets ma pause à 45 min"), "pause de 45 min")
        XCTAssertEqual(QuickTyping.fixed("on m'a prolongé jusqu'à 20h"), "je finis à 20h aujourd'hui")
        XCTAssertEqual(QuickTyping.fixed("je reste jusqu'à 21h30 ce soir"), "je finis à 21h30 aujourd'hui")
        XCTAssertEqual(QuickTyping.fixed("je suis rentré"), "je sors du taf")
        XCTAssertEqual(QuickTyping.fixed("je suis rentré à 20h"), "je suis rentré à 20h")
        XCTAssertEqual(ask("annule ma pause").moduleID, "breaks")
        XCTAssertEqual(ask("c'est quoi mon objectif").moduleID, "savings")
        XCTAssertTrue(ask("je pars plus tôt aujourd'hui").text.hasPrefix("À quelle heure"))
    }

    func testStayingLaterMovesTonightsEnd() {
        let calendar: Calendar = TestCalendar.paris
        let now: Date = makeDate(calendar, 2027, 1, 13, 15, 0)
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(calendar, 2027, 1, 13, 14, 0), end: makeDate(calendar, 2027, 1, 13, 18, 0))]
        let change: PlanChange? = PlanChange.read(QuickTyping.fixed("on m'a prolongé jusqu'à 20h"), facts: facts, now: now, calendar: calendar)
        XCTAssertEqual(change?.moved?.end, makeDate(calendar, 2027, 1, 13, 20, 0))
        XCTAssertNotNil(PlanChange.read(QuickTyping.fixed("je reste jusqu'à 21h30 ce soir"), facts: facts, now: now, calendar: calendar))
    }

    func testTwoDatesMakeAPeriod() {
        let calendar: Calendar = TestCalendar.paris
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        func label(_ text: String) -> String? { return AskSpan.read(DonneesText.words(text), now: now, calendar: calendar)?.label }
        func first(_ text: String) -> Date? { return AskSpan.read(DonneesText.words(text), now: now, calendar: calendar)?.interval.start }
        XCTAssertEqual(label("combien d'heures du 1er au 15 janvier"), "du 1er au 15 janvier")
        XCTAssertEqual(label("combien d'heures du 15 décembre au 10 janvier"), "du 15 décembre au 10 janvier")
        XCTAssertEqual(first("combien d'heures du 15 décembre au 10 janvier"), makeDate(calendar, 2026, 12, 15, 0, 0))
        XCTAssertEqual(label("combien entre le 1er et le 10 janvier"), "du 1er au 10 janvier")
        XCTAssertEqual(label("combien du 28 au 3 février"), "du 28 janvier au 3 février")
        XCTAssertEqual(first("mon planning du 5 au 10"), makeDate(calendar, 2027, 2, 5, 0, 0))
        XCTAssertEqual(first("combien j'ai bossé du 20 au 25"), makeDate(calendar, 2026, 12, 20, 0, 0))
        XCTAssertEqual(first("combien d'heures du 1er au 28 février 2026"), makeDate(calendar, 2026, 2, 1, 0, 0))
        for other in ["de 9 à 17", "de 9h à 17h", "du 40 au 50 janvier", "du 31 au 35", "du taf au lit"] { XCTAssertNil(label(other), other) }
    }

    func testHoursBetweenTwoDates() {
        let calendar: Calendar = TestCalendar.paris
        let now: Date = makeDate(calendar, 2027, 1, 13, 11, 0)
        var facts: AppFacts = AppFacts()
        facts.sessions = [2, 5, 9, 12].map { SessionFact(start: makeDate(calendar, 2027, 1, $0, 10, 0), end: makeDate(calendar, 2027, 1, $0, 14, 0)) }
        let answer: AskAnswer = AskRules.answer("combien d'heures du 1er au 9 janvier", facts: facts, now: now, calendar: calendar, money: { "\($0)" })
        XCTAssertEqual(answer.text, "12 h de taf du 1er au 9 janvier.")
        XCTAssertNotNil(LeaveWish.read("absent du 20 au 22", now: now, calendar: calendar))
        XCTAssertNil(LeaveWish.read("Karim absent samedi", now: now, calendar: calendar))
        XCTAssertEqual(BigDays.read("partiels du 1er au 5 février", now: now, calendar: calendar)?.date, makeDate(calendar, 2027, 2, 1, 0, 0))
    }
}
