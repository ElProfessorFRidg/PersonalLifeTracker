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
