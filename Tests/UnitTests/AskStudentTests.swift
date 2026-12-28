import XCTest
@testable import PersonalLifeTracker

/// Les questions d'un lycéen, avec ou sans taf.
final class AskStudentTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    /// Mercredi 6 janvier 2027.
    private var now: Date { return makeDate(calendar, 2027, 1, 6, 17, 30) }

    private func ask(_ question: String, works: Bool = false) -> AskAnswer {
        let school: UUID = UUID()
        var facts: AppFacts = AppFacts()
        facts.places = [PlaceFact(id: school, name: "Lycée", type: .cours, latitude: 48, longitude: 2)]
        facts.shifts = [ShiftFact(start: makeDate(calendar, 2027, 1, 7, 8, 0), end: makeDate(calendar, 2027, 1, 7, 12, 0), activity: .education, placeID: school),
                        ShiftFact(start: makeDate(calendar, 2027, 1, 8, 9, 0), end: makeDate(calendar, 2027, 1, 8, 11, 0), activity: .education, placeID: school)]
        if works { facts.contracts = [ContractFact(start: makeDate(calendar, 2026, 9, 1, 0, 0), weeklyHours: 12, hourlyGross: 12.31)] }
        let classes: [ClassSlot] = facts.shifts.map { ClassSlot(subject: "Maths", start: $0.start, end: $0.end, placeUID: school) }
        let read: AskAnswer = AskRules.answer(question, facts: facts, now: now, calendar: calendar, classes: classes, homework: []) { (amount: Double) -> String in "\(amount) €" }
        return AskTopics.orClosest(read, question: question)
    }

    func testHoursMeanClassesWhenThereIsNoJob() {
        XCTAssertEqual(ask("je commence à quelle heure demain").text, "Tu commences à 08:00 jeudi 7 janvier.")
        XCTAssertEqual(ask("je sors à quelle heure demain").text, "Tu finis à 12:00 jeudi 7 janvier.")
        XCTAssertEqual(ask("je commence à quelle heure demain", works: true).text, "Rien de prévu en taf jeudi 7 janvier.")
    }

    /// « J'ai cours vendredi ? » parle du vendredi qui vient, pas du dernier.
    func testClassesThisFriday() {
        XCTAssertEqual(ask("j'ai cours vendredi ?").text, "Vendredi 8 janvier : de 09:00 à 11:00.")
        XCTAssertEqual(ask("j'ai taf vendredi ?", works: true).text, "Rien de prévu en taf vendredi 8 janvier.")
    }

    func testStudentQuestions() {
        for (question, start, module) in [("permis à 17 ans", "Le permis s'obtient dès 17 ans", "driving_licence"), ("le code c'est combien", "L'examen du code coûte 30 €", "driving_licence"), ("combien coûte le permis", "Ça change d'une auto-école", "driving_licence"),
                                          ("pass culture", "50 € à 17 ans et 150 € à 18 ans", ""), ("convention de stage", "Ton école la fournit", "internship_log"), ("je cherche un stage", "Note chaque candidature", "job_hunt"),
                                          ("je donne des cours", "C'est un taf", ""), ("payé combien un baby sitting", "Au moins le SMIC : 12,51 €", ""), ("je stresse pour le bac", "Une chose à la fois", "flashcards"), ("j'ai besoin d'argent", "Un job à côté", "job_hunt")] {
            let answer: AskAnswer = ask(question)
            XCTAssertTrue(answer.understood && answer.text.hasPrefix(start), "\(question) : \(answer.text)")
            XCTAssertEqual(answer.moduleID, module, question)
            if answer.source != nil { XCTAssertTrue(answer.basis?.contains("À vérifier") == true, question) }
        }
        XCTAssertEqual(ask("c'est quand mon prochain contrôle").phrase, "contrôle de maths jeudi")
        XCTAssertEqual(ask("j'ai besoin d'argent", works: true).phrase, "je veux gagner 200 €")
        XCTAssertEqual(ask("mon code de casier").moduleID, "place_memos")
    }

    /// Un mot commun ne suffit pas à envoyer sur un écran sans rapport.
    func testFallbackNeedsMoreThanHalfTheWords() {
        XCTAssertNil(ask("réduction train jeune").moduleID)
        XCTAssertFalse(ask("face id").text.contains("créneau"))
        XCTAssertNotNil(ask("régler ma convention").moduleID)
    }
}
