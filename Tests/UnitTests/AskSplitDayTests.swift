import XCTest
@testable import PersonalLifeTracker

/// Un serveur, midi et soir du mardi au samedi : pendant la coupure, le midi déjà fait compte.
final class AskSplitDayTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    /// Mercredi 6 janvier 2027, 15 h 30 : entre les deux services.
    private var now: Date { return makeDate(calendar, 2027, 1, 6, 15, 30) }

    private func facts() -> AppFacts {
        let bar: PlaceFact = PlaceFact(id: UUID(), name: "Le Bistrot", type: .taf, latitude: 48, longitude: 2)
        var facts: AppFacts = AppFacts()
        facts.places = [bar]
        facts.contracts = [ContractFact(kind: .cdi, start: makeDate(calendar, 2026, 9, 1, 0, 0), weeklyHours: 39, hourlyGross: 13.5, placeIDs: [bar.id])]
        for week in 0...12 {
            for day in 1...5 {
                guard let date = calendar.date(byAdding: .day, value: day - 7 * week, to: makeDate(calendar, 2027, 1, 4, 0, 0)) else { continue }
                for (from, to) in [(11.0, 15.0), (18.5, 23.5)] {
                    let start: Date = date.addingTimeInterval(from * 3_600), end: Date = date.addingTimeInterval(to * 3_600)
                    if end < now { facts.sessions.append(SessionFact(activity: .work, start: start, end: end, placeID: bar.id)) } else { facts.shifts.append(ShiftFact(start: start, end: end, activity: .work, placeID: bar.id)) }
                }
            }
        }
        facts.sessions.sort { $0.start < $1.start }
        facts.shifts.sort { $0.start < $1.start }
        return facts
    }

    private func ask(_ question: String) -> AskAnswer {
        return AskRules.answer(question, facts: facts(), now: now, calendar: calendar) { (amount: Double) -> String in "\(amount) €" }
    }

    func testTheBreakIsNow() {
        XCTAssertEqual(ask("ma coupure").text, "3 h 30 aujourd'hui, de 15:00 à 18:30.")
        XCTAssertEqual(ask("combien de temps de coupure ce soir").text, "3 h 30 aujourd'hui, de 15:00 à 18:30.")
        XCTAssertEqual(ask("j'ai le temps de rentrer ?").text, "Il te reste 3 h, tu reprends à 18:30.")
        XCTAssertEqual(ask("combien de coupures cette semaine").text, "5 coupures cette semaine.")
    }

    /// Le planning s'arrête samedi : dimanche et lundi se lisent dans les habitudes.
    func testDaysOffBeyondThePlanning() {
        let answer: AskAnswer = ask("je suis en repos quand")
        XCTAssertTrue(answer.text.hasPrefix("Dimanche 10 janvier, lundi 11 janvier"), answer.text)
        XCTAssertEqual(answer.basis, "D'après ton planning et tes jours d'habitude.")
        XCTAssertEqual(ask("j'ai deux jours de repos d'affilée quand").text, "Du dimanche 10 janvier au lundi 11 janvier, 2 jours libres.")
        XCTAssertTrue(ask("c'est quand mon prochain week-end").text.hasPrefix("Aucun d'ici"))
    }

    func testClosingsCountTheShiftsAlreadyDone() {
        // Vendredi 1er, samedi 2 et mardi 5 faits, puis mercredi à samedi prévus.
        XCTAssertEqual(ask("j'ai fermé combien de fois ce mois-ci").text, "7 fermetures ce mois-ci.")
    }

    func testServiceWords() {
        for (question, start) in [("je suis de service ce soir ?", "Mercredi 6 janvier : de 18:30"), ("combien en décembre", "2"), ("amplitude max", "13 h"), ("les 39h c'est payé comment", "35 h au taux normal, puis 4 h"), ("la caisse est fausse", "Ça arrive"),
                                  ("un client est parti sans payer", "Ça arrive"), ("on me retire de l'argent de ma paie", "Les amendes sont interdites"), ("je me suis brûlé", "Soigne-toi"), ("chaussures de sécurité", "C'est à ton patron"), ("repas compris", "En café")] {
            let answer: AskAnswer = ask(question)
            XCTAssertTrue(answer.understood && answer.text.hasPrefix(start), "\(question) : \(answer.text)")
        }
    }
}
