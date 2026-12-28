import XCTest
@testable import PersonalLifeTracker

/// Des phrases qui annoncent sans donner les heures, et un horaire qui change en plein service. Le 6 janvier 2027 est un mercredi.
final class AskStatedTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func facts() -> AppFacts {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: makeDate(cal, 2026, 9, 1, 0, 0), weeklyHours: 24, hourlyGross: 12.51)]
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 6, 21, 0), end: makeDate(cal, 2027, 1, 7, 7, 0)),
                        ShiftFact(start: makeDate(cal, 2027, 1, 9, 9, 0), end: makeDate(cal, 2027, 1, 9, 17, 0))]
        return facts
    }

    private func ask(_ question: String) -> AskAnswer {
        return AskRules.answer(question, facts: facts(), now: makeDate(cal, 2027, 1, 6, 12, 0), calendar: cal) { String(format: "%.2f €", $0) }
    }

    func testAsksTheHoursThatAreMissing() {
        XCTAssertEqual(ask("je suis du matin lundi").phrase, "lundi 7h 14h")
        XCTAssertEqual(ask("je fais l'ouverture vendredi").phrase, "vendredi 7h 14h")
        XCTAssertEqual(ask("je suis de fermeture samedi").text, "Samedi : de 09:00 à 17:00.")
        XCTAssertEqual(ask("ils ont changé mon samedi").phrase, "samedi 10h 19h finalement")
        XCTAssertEqual(ask("mon avenant se termine quand ?").phrase, "mon contrat repasse à 24h le 1er mars")
    }

    /// Ce que la réponse propose d'écrire se lit vraiment.
    func testTheProposedPhraseWorks() {
        for question in ["je suis du matin lundi", "ils ont changé mon samedi", "mon avenant se termine quand ?"] {
            let phrase: String = ask(question).phrase ?? ""
            XCTAssertNotNil(QuickWish.read(phrase, categories: [], facts: facts(), isRunning: false, now: makeDate(cal, 2027, 1, 6, 12, 0), calendar: cal), phrase)
        }
    }

    func testRotationAndSwaps() {
        XCTAssertEqual(ask("je suis en 3x8").moduleID, "schedule_rotation")
        XCTAssertEqual(ask("une semaine sur deux je bosse le samedi").moduleID, "schedule_rotation")
        XCTAssertEqual(ask("je peux changer de jour ?").moduleID, "shift_swaps")
        XCTAssertEqual(ask("mon chef m'a mis des heures en moins").message, .pay)
    }

    /// À trois heures du matin, « je termine à 6h » parle de la nuit commencée hier.
    func testTheRunningNightIsTheOneThatChanges() {
        let now: Date = makeDate(cal, 2027, 1, 7, 3, 0)
        for (text, hour) in [("je termine à 6h", 6), ("je reste jusqu'à 8h", 8)] {
            XCTAssertEqual(PlanChange.read(text, facts: facts(), now: now, calendar: cal)?.moved, DateInterval(start: makeDate(cal, 2027, 1, 6, 21, 0), end: makeDate(cal, 2027, 1, 7, hour, 0)), text)
        }
    }

    func testStayingLateIsReadFromTheField() {
        let read: QuickWish? = QuickWish.read("je reste jusqu'à 8h", categories: [], facts: facts(), isRunning: true, now: makeDate(cal, 2027, 1, 7, 3, 0), calendar: cal)
        guard case .plan(let change)? = read else { return XCTFail("rien de lu") }
        XCTAssertEqual(change.moved?.end, makeDate(cal, 2027, 1, 7, 8, 0))
    }

    func testTheShopClosesEarlier() {
        let now: Date = makeDate(cal, 2027, 1, 6, 12, 0)
        XCTAssertEqual(PlanChange.read("on ferme plus tôt samedi à 15h", facts: facts(), now: now, calendar: cal)?.moved?.end, makeDate(cal, 2027, 1, 9, 15, 0))
        XCTAssertNil(PlanChange.read("je suis remplacé samedi", facts: facts(), now: now, calendar: cal)?.moved)
        XCTAssertEqual(PlanChange.read("je suis remplacé samedi", facts: facts(), now: now, calendar: cal)?.shifts.count, 1)
    }

    /// Un endroit de vacances, une visite : la croix suffit, et la réponse le dit.
    func testNothingPlacesAreForgottenWithTheCross() {
        for text in ["c'est pas chez moi", "je suis juste passé", "arrête de me demander"] {
            XCTAssertEqual(ask(text).page, .places, text)
            XCTAssertTrue(ask(text).text.contains("croix"), text)
        }
        XCTAssertEqual(ask("je suis en vacances chez mes parents").moduleID, "leave")
    }

    func testTheBossNeedsYouOrNot() {
        XCTAssertEqual(ask("on a besoin de toi dimanche").phrase, "dimanche 10h 18h")
        XCTAssertTrue(ask("ils ont besoin de moi samedi").text.contains("Tu bosses déjà samedi"))
        let change: PlanChange? = PlanChange.read("pas besoin de toi samedi", facts: facts(), now: makeDate(cal, 2027, 1, 6, 12, 0), calendar: cal)
        XCTAssertEqual(change?.shifts.count, 1)
        XCTAssertNil(change?.moved)
    }

    /// Aucune session hier, mais un créneau prévu : une seule heure dite suffit.
    func testOneHourIsEnoughWhenThePlanKnowsTheOther() {
        var planned: AppFacts = facts()
        planned.shifts.append(ShiftFact(start: makeDate(cal, 2027, 1, 5, 17, 0), end: makeDate(cal, 2027, 1, 5, 21, 0)))
        let now: Date = makeDate(cal, 2027, 1, 6, 12, 0)
        let wanted: [(String, Date, Date)] = [("hier j'ai fini à 21h30", makeDate(cal, 2027, 1, 5, 17, 0), makeDate(cal, 2027, 1, 5, 21, 30)),
                                              ("hier j'ai commencé à 16h45", makeDate(cal, 2027, 1, 5, 16, 45), makeDate(cal, 2027, 1, 5, 21, 0)),
                                              ("corrige hier 17h 21h30", makeDate(cal, 2027, 1, 5, 17, 0), makeDate(cal, 2027, 1, 5, 21, 30))]
        for (text, start, end) in wanted {
            guard case .change(let change)? = AskReading.correction(text, facts: planned, now: now, calendar: cal) else { XCTFail(text); continue }
            XCTAssertEqual(change.action, .create(start: start, end: end, activity: .work), text)
        }
        let answer: AskAnswer = AskRules.answer("j'ai oublié de pointer hier", facts: planned, now: now, calendar: cal) { String(format: "%.2f €", $0) }
        XCTAssertEqual(answer.phrase, "j'ai bossé hier de 17h à 21h")
    }

    func testRaiseAndThingsToTake() {
        XCTAssertEqual(JobSaying.hourly("j'ai ete augmente 13 €"), 1_300)
        XCTAssertEqual(JobSaying.hourly("je suis paye 13 euros de l'heure maintenant"), 1_300)
        XCTAssertEqual(Todos.typed("n'oublie pas mes chaussures", now: makeDate(cal, 2027, 1, 6, 12, 0), calendar: cal)?.text, "Prendre mes chaussures")
    }
}
