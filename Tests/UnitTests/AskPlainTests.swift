import XCTest
@testable import PersonalLifeTracker

/// Rater un shift, une paie trop courte, deux mois à comparer. Mercredi 13 janvier 2027, midi, contrat à 10 h et 12 € de l'heure.
final class AskPlainTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func ask(_ question: String) -> AskAnswer {
        let now: Date = makeDate(calendar, 2027, 1, 13, 12, 0)
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(calendar, 2027, 1, 16, 14, 0), end: makeDate(calendar, 2027, 1, 16, 18, 0), activity: .work)]
        facts.contracts = [ContractFact(start: makeDate(calendar, 2026, 11, 1, 0, 0), weeklyHours: 10, hourlyGross: 12)]
        facts.sessions = [
            SessionFact(activity: .work, start: makeDate(calendar, 2026, 11, 7, 14, 0), end: makeDate(calendar, 2026, 11, 7, 20, 0)),
            SessionFact(activity: .work, start: makeDate(calendar, 2026, 12, 5, 9, 0), end: makeDate(calendar, 2026, 12, 5, 19, 0))
        ]
        return AskRules.answer(question, facts: facts, now: now, calendar: calendar) { (value: Double) -> String in "\(Int(value.rounded())) €" }
    }

    func testAMissedShift() {
        XCTAssertEqual(ask("combien je perds si je loupe samedi").text, "Environ 48 € brut, samedi 16 janvier.")
        XCTAssertEqual(ask("combien je perds si je loupe demain").text, "Rien, t'as pas de taf jeudi 14 janvier.")
    }

    func testAShortPay() {
        XCTAssertEqual(ask("il manque 30 euros sur ma paie").moduleID, "payslip_check")
        XCTAssertEqual(ask("ma fiche de paie dit 7 heures").text, "T'as noté 10 h en décembre : 3 h de moins sur la fiche.")
        XCTAssertEqual(ask("ma fiche de paie dit 7 heures").message, .pay)
        XCTAssertEqual(ask("ma fiche de paie dit 10h c'est normal ?").text, "Oui, t'as noté 10 h en décembre.")
    }

    func testTwoNamedMonths() {
        let found: AskAnswer = ask("compare décembre et novembre")
        XCTAssertEqual(found.text, "Décembre : 10 h. Novembre : 6 h.")
        XCTAssertEqual(found.bars.count, 2)
        XCTAssertEqual(ask("j'ai plus gagné en novembre ou en décembre").text, "Novembre : 72 € brut. Décembre : 120 € brut.")
    }

    func testReceivedOrChanged() {
        XCTAssertEqual(ask("mon manager m'a envoyé le planning par sms").moduleID, "planning_text")
        XCTAssertEqual(ask("mon chef m'a envoyé une photo du planning").page, .planningImport)
        XCTAssertEqual(ask("ils m'ont ajouté des heures sans me demander").moduleID, "notice_check")
    }

    func testASecondJob() {
        XCTAssertEqual(ask("je peux avoir un deuxième boulot").moduleID, "age_rules")
        XCTAssertEqual(ask("j'ai deux patrons c'est légal").moduleID, "age_rules")
    }

    func testInPassing() {
        XCTAssertEqual(ask("donne moi une raison d'y aller").text, "Environ 48 € brut, et à 18:00 c'est plié.")
        XCTAssertTrue(ask("tu sers à quoi").understood)
        XCTAssertTrue(ask("le dernier métro est à quelle heure").understood)
    }

    /// Une nouvelle se dit sans question : la réponse mène là où elle se note.
    func testNewsGoesWhereItIsKept() {
        XCTAssertEqual(ask("mon chef c'est Karim 0612345678").moduleID, "work_contacts")
        XCTAssertEqual(ask("aujourd'hui c'était l'enfer").moduleID, "rough_day")
        XCTAssertEqual(ask("je commence chez Leclerc le 1er février").page, .employment)
        XCTAssertEqual(ask("mon jour de paie c'est le 5").moduleID, "pay_date")
        XCTAssertEqual(ask("ma paie de décembre 612 euros").moduleID, "payslip_check")
        XCTAssertNotEqual(ask("j'ai touché 100 euros de mamie").moduleID, "payslip_check")
        XCTAssertEqual(ask("réveil à 6h30").moduleID, "wake_alarm")
    }

    func testQuickNotes() {
        let now: Date = makeDate(calendar, 2027, 1, 13, 12, 0)
        XCTAssertEqual(LeaveWish.read("pose le 15 mars", now: now, calendar: calendar)?.first, makeDate(calendar, 2027, 3, 15, 0, 0))
        XCTAssertEqual(Groceries.typed("lait oeufs pain à acheter")?.count, 3)
        XCTAssertNil(Groceries.typed("un vélo à acheter"))
    }

    /// « Les mardis et jeudis » revient chaque semaine, comme « tous les mardis ».
    func testPluralDaysComeBack() throws {
        let now: Date = makeDate(calendar, 2027, 1, 13, 12, 0)
        let every: PlanningEvery = try XCTUnwrap(PlanningEvery.find("les mardis et jeudis 18h-22h jusqu'au 30 juin", now: now, calendar: calendar))
        XCTAssertEqual(every.days, [1, 3])
        XCTAssertEqual(every.until, makeDate(calendar, 2027, 6, 30, 0, 0))
        XCTAssertNil(PlanningEvery.find("du lundi au vendredi 9h-17h sauf les mercredis", now: now, calendar: calendar))
    }

    func testStillHowLong() {
        XCTAssertEqual(ask("encore combien de temps ?"), ask("je finis dans combien de temps ?"))
        XCTAssertTrue(ask("encore combien de temps ?").understood)
    }

    func testLostPayslipWaterAndLeaveInitials() {
        XCTAssertEqual(ask("j'ai perdu ma fiche de paie").text, "Demande un double à ton employeur, il doit en garder un 5 ans.")
        XCTAssertEqual(ask("j'ai pas eu ma fiche de paie").message, .payslip)
        XCTAssertEqual(ask("on peut m'empêcher de boire de l'eau").source?.title, "Code du travail, R4225-2")
        XCTAssertEqual(ask("combien de cp il me reste").text, ask("combien de congés il me reste").text)
        XCTAssertEqual(ask("j'ai un samedi libre bientôt ?").text, "Aucun samedi libre dans ton planning.")
        XCTAssertFalse(ask("combien il me reste avant 21 ans").understood)
    }
}
