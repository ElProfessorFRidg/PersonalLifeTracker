import XCTest
@testable import PersonalLifeTracker

/// Questions sur les cours : matière, salle, programme du jour.
final class AskClassesTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        c.locale = Locale(identifier: "fr_FR")
        return c
    }()

    /// Lundi 11 janvier 2027, 9 h 30.
    private var now: Date { return makeDate(cal, 2027, 1, 11, 9, 30) }

    private func slot(_ subject: String, _ day: Int, _ from: Int, _ to: Int, room: String? = nil) -> ClassSlot {
        return ClassSlot(subject: subject, start: makeDate(cal, 2027, 1, day, from, 0), end: makeDate(cal, 2027, 1, day, to, 0), placeUID: nil, room: room)
    }

    private var classes: [ClassSlot] {
        return [slot("Français", 11, 9, 10, room: "A12"), slot("Mathématiques", 11, 10, 12, room: "B204"), slot("SVT", 12, 8, 10, room: "Labo 2"),
                slot("Physique-chimie", 12, 10, 12), slot("Mathématiques", 14, 8, 9, room: "C3")]
    }

    private func ask(_ question: String, classes: [ClassSlot]? = nil) -> AskAnswer {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 12, 17, 0), end: makeDate(cal, 2027, 1, 12, 20, 0), activity: .work)]
        return AskRules.answer(question, facts: facts, now: now, calendar: cal, classes: classes ?? self.classes, money: { "\($0) €" })
    }

    func testNextClassAndRoom() {
        XCTAssertTrue(ask("C'est quoi mon prochain cours ?").text.hasPrefix("Mathématiques, B204 : lundi 11 janvier de 10:00"))
        XCTAssertTrue(ask("Prochain cours").text.hasPrefix("Mathématiques, B204"))
        XCTAssertTrue(ask("C'est quelle salle ?").text.hasPrefix("A12, pour Français"))
    }

    func testNamedSubject() {
        XCTAssertTrue(ask("J'ai maths quand ?").text.hasPrefix("Mathématiques, B204 : lundi 11"))
        XCTAssertTrue(ask("j'ai maths jeudi à quelle heure").text.hasPrefix("Mathématiques, C3 : jeudi 14"))
        XCTAssertTrue(ask("Quelle salle pour la SVT ?").text.hasPrefix("Labo 2, pour SVT, mardi 12"))
        XCTAssertTrue(ask("Le cours de physique c'est où ?").text.hasPrefix("Physique-chimie : mardi 12"))
        XCTAssertTrue(ask("Quelle salle en physique ?").text.hasPrefix("Je connais pas la salle de Physique-chimie"))
        XCTAssertEqual(ask("J'ai maths demain ?").text, "Pas de Mathématiques mardi 12 janvier.")
    }

    func testProgramOfADayMixesWorkAndClasses() {
        let lines = ask("J'ai quoi demain ?").text.components(separatedBy: "\n")
        XCTAssertEqual(lines.first, "Mardi 12 janvier")
        XCTAssertEqual(lines.count, 4)
        XCTAssertTrue(lines.last?.hasSuffix(": Taf") ?? false)
        XCTAssertEqual(ask("J'ai quoi comme cours mardi").text.components(separatedBy: "\n").count, 3)
        XCTAssertEqual(ask("J'ai quoi mercredi ?").text, "Rien de prévu mercredi 13 janvier.")
    }

    /// Les autres questions gardent leur réponse.
    func testOtherQuestionsAreUntouched() {
        XCTAssertTrue(ask("Je bosse quand ?").text.contains("mardi 12 janvier"))
        XCTAssertTrue(ask("Je bosse demain ?").text.hasPrefix("Mardi 12 janvier : de"))
        XCTAssertTrue(ask("C'est quoi le SMIC ?").basis?.hasPrefix("Lexique") ?? false)
        XCTAssertTrue(ask("Combien j'ai fait de cours cette semaine").text.hasPrefix("J'ai aucune heure de cours"))
        XCTAssertEqual(ask("Quelle salle ?", classes: []).text, "J'ai aucun cours à venir.")
    }
}
