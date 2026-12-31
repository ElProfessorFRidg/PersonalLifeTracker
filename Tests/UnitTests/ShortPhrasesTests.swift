import XCTest
@testable import PersonalLifeTracker

/// Les phrases courtes de tous les jours, dites dans la recherche.
final class ShortPhrasesTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    /// Lundi 11 janvier 2027, 18 h.
    private var now: Date { return makeDate(calendar, 2027, 1, 11, 18, 0) }

    private func wish(_ line: String, facts: AppFacts = AppFacts()) -> QuickWish? {
        return QuickWish.read(line, categories: ["Repas", "Transport"], subjects: ["Maths"], facts: facts, isRunning: false, now: now, calendar: calendar)
    }

    func testMomentWithoutAnHour() {
        for (line, name, day, hour) in [("resto vendredi soir", "Resto", 15, 20), ("ciné demain aprem avec Léa", "Ciné avec Léa", 12, 15), ("dentiste jeudi matin", "Dentiste", 14, 10)] {
            guard case .moment(let moment)? = wish(line) else { XCTFail(line); continue }
            XCTAssertEqual(moment.name, name)
            XCTAssertEqual(moment.start, makeDate(calendar, 2027, 1, day, hour, 0), line)
        }
        for line in ["vendredi soir", "maths jeudi matin", "taf vendredi soir", "Tom samedi soir"] {
            if case .moment? = wish(line) { XCTFail(line) }
        }
        XCTAssertNil(PersonalMoment.missing("resto vendredi soir"))
    }

    func testMust() {
        for (line, text) in [("faut que j'appelle la CAF", "Appeler la CAF"), ("il faut que je rende les clés vendredi", "Rendre les clés"), ("il faut appeler la banque", "Appeler la banque"), ("faut que j'aille chercher un colis demain", "Aller chercher un colis")] {
            guard case .todo(let todo)? = wish(line) else { XCTFail("\(line) : \(String(describing: wish(line)))"); continue }
            XCTAssertEqual(todo.text, text)
        }
    }

    func testShortOnes() {
        XCTAssertEqual(wish("focus 25 min"), .focus(minutes: 25))
        XCTAssertEqual(wish("Concentration de 1h"), .focus(minutes: 60))
        XCTAssertEqual(wish("en retard de 10 min"), .late(minutes: 10))
        XCTAssertEqual(wish("j'ai 15 minutes de retard"), .late(minutes: 15))
        XCTAssertEqual(wish("mets 50 de côté pour la moto"), .saving(cents: 5000, goal: "la moto"))
        XCTAssertEqual(wish("j'ai mis 12,50 € de côté"), .saving(cents: 1250, goal: ""))
        for line in ["train en retard de 10 min", "hier j'avais 10 min de retard", "focus", "retard", "combien j'ai mis de côté"] {
            switch wish(line) {
            case .focus?, .late?, .saving?: XCTFail(line)
            default: break
            }
        }
    }

    func testJobSayings() {
        XCTAssertEqual(wish("virement reçu 612,40"), .paid(cents: 61_240))
        XCTAssertEqual(wish("j'ai reçu 1 250 € de paie"), .paid(cents: 125_000))
        XCTAssertEqual(wish("j'ai touché 450 € ce mois"), .paid(cents: 45_000))
        XCTAssertEqual(wish("je gagne 12,50 de l'heure"), .hourly(cents: 1250))
        XCTAssertEqual(wish("taux horaire 11,88 €"), .hourly(cents: 1188))
        XCTAssertEqual(wish("code du casier 4512"), .memo("Code du casier 4512"))
        XCTAssertEqual(wish("note : code vestiaire 45B12"), nil, "ni un code à chiffres, ni autre chose")
        XCTAssertEqual(wish("note le code de l'alarme 2580"), .memo("Code de l'alarme 2580"))
        for line in ["j'ai reçu 15 € de pourboires", "je gagne 10 € net de l'heure", "code postal 75011", "code promo 2027", "combien j'ai touché ce mois", "je serai payé le 5", "code de la route le 12 mars", "j'ai pas reçu ma paie de 450 €"] {
            switch wish(line) {
            case .paid?, .hourly?, .memo?: XCTFail(line)
            default: break
            }
        }
    }

    func testPaidMonth() {
        func month(_ rule: ArgentPayDayRule?, _ m: Int, _ d: Int) -> Date { return JobSaying.paidMonth(rule: rule, now: makeDate(calendar, 2027, m, d, 12, 0), calendar: calendar) }
        XCTAssertEqual(month(nil, 2, 3), makeDate(calendar, 2027, 1, 1, 0, 0))
        XCTAssertEqual(month(nil, 2, 27), makeDate(calendar, 2027, 2, 1, 0, 0))
        let fifth: ArgentPayDayRule = ArgentPayDayRule(day: 5, monthOffset: 1, shift: .none)
        XCTAssertEqual(month(fifth, 2, 4), makeDate(calendar, 2027, 1, 1, 0, 0), "un jour en avance")
        XCTAssertEqual(month(fifth, 2, 8), makeDate(calendar, 2027, 1, 1, 0, 0))
        XCTAssertEqual(month(fifth, 2, 20), makeDate(calendar, 2027, 1, 1, 0, 0))
    }

    func testForgottenShift() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(calendar, 2027, 1, 9, 14, 0), end: makeDate(calendar, 2027, 1, 9, 18, 0), activity: .work), ShiftFact(start: makeDate(calendar, 2027, 1, 10, 9, 0), end: makeDate(calendar, 2027, 1, 10, 13, 0), activity: .work)]
        facts.sessions = [SessionFact(activity: .work, start: makeDate(calendar, 2027, 1, 10, 9, 5), end: makeDate(calendar, 2027, 1, 10, 13, 0))]
        guard case .change(let change)? = AskReading.correction("j'ai oublié de pointer", facts: facts, now: now, calendar: calendar) else { return XCTFail("rien lu") }
        XCTAssertEqual(change.action, .create(start: makeDate(calendar, 2027, 1, 9, 14, 0), end: makeDate(calendar, 2027, 1, 9, 18, 0), activity: .work))
        XCTAssertEqual(change.summary, "J'ajoute samedi 9 janvier, de 14:00 à 18:00 ?")
        // Tout est noté : on demande les heures.
        XCTAssertNil(AskReading.correction("j'ai oublié de pointer", facts: AppFacts(), now: now, calendar: calendar))
        XCTAssertTrue(AskRules.answer("j'ai oublié de pointer", facts: AppFacts(), now: now, calendar: calendar, money: { "\($0)" }).understood)
        XCTAssertNotNil(AskReading.correction("hier 14h 18h", facts: AppFacts(), now: now, calendar: calendar), "la phrase donnée en exemple se lit")
    }

    func testPicksTheJar() {
        let data: ArgentSavingsData = ArgentSavingsData(goals: [ArgentGoal(name: "Plein", targetCents: 100, savedCents: 100), ArgentGoal(name: "Vacances", targetCents: 50_000), ArgentGoal(name: "Moto", targetCents: 90_000)])
        XCTAssertEqual(QuickWish.goal("la moto", in: data)?.name, "Moto")
        XCTAssertEqual(QuickWish.goal("", in: data)?.name, "Vacances")
        XCTAssertNil(QuickWish.goal("un vélo", in: data))
    }

    func testDaysOff() {
        guard case .leave(let leave)? = wish("RTT vendredi") else { return XCTFail("RTT") }
        XCTAssertEqual(leave.kind, .other)
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(calendar, 2027, 1, 13, 9, 0), end: makeDate(calendar, 2027, 1, 13, 13, 0), activity: .work)]
        guard case .plan(let change)? = wish("mercredi j'y vais pas", facts: facts) else { return XCTFail("j'y vais pas") }
        XCTAssertNil(change.moved)
    }
}
