import XCTest
@testable import PersonalLifeTracker

final class AskSchoolTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func ask(_ question: String, grades: BacGrades? = nil, exam: ExamPeriod? = nil) -> AskAnswer {
        return AskRules.answer(question, facts: AppFacts(), now: makeDate(cal, 2026, 12, 25, 10, 0), calendar: cal, grades: grades, exam: exam, money: { "\($0)" })
    }

    func testParcoursupDates() {
        XCTAssertEqual(ask("c'est quand Parcoursup ?").text, "Inscription et vœux ouverts : lundi 18 janvier, dans 24 jours.")
        XCTAssertEqual(ask("la date limite des voeux").text, "Dernier jour pour tes vœux : jeudi 11 mars, dans 76 jours.")
        XCTAssertEqual(ask("quand confirmer mes voeux").text, "Dernier jour pour confirmer : jeudi 1er avril, dans 97 jours.")
    }

    func testTheGradeToAimFor() {
        let grades: BacGrades = BacGrades(target: 1200, notes: ["french_written": 800, "french_oral": 800])
        XCTAssertEqual(ask("il me faut combien pour le bac", grades: grades).text, "Il te faut 12,5 sur le reste pour avoir 12 au bac. Ta moyenne est à 8.")
        // 1 400 - 80 = 1 320 sur 90, soit 14,67.
        XCTAssertEqual(ask("il me faut combien pour la mention bien ?", grades: grades).text, "Il te faut 14,7 sur le reste pour avoir 14 au bac. Ta moyenne est à 8.")
        XCTAssertTrue(ask("mention très bien possible ?", grades: grades).text.contains("16 au bac"))
        XCTAssertEqual(ask("ma moyenne au bac").text, "Tape tes notes dans « Ma note au bac » et je te réponds.")
    }

    func testExamDates() {
        XCTAssertEqual(ask("c'est quand le bac ?").text, "Philosophie : lundi 14 juin à 08:00, dans 171 jours.")
        XCTAssertEqual(ask("le brevet c'est quand").text, "Français : jeudi 24 juin à 08:00, dans 181 jours.")
        let own: ExamPeriod = ExamPeriod(title: "Partiels", startDay: makeDate(cal, 2027, 1, 4, 0, 0), endDay: makeDate(cal, 2027, 1, 8, 0, 0))
        XCTAssertEqual(ask("mes examens c'est quand", exam: own).text, "Partiels commence lundi 4 janvier, dans 10 jours.")
    }

    func testMoneyQuestionsAreLeftAlone() {
        XCTAssertFalse(ask("combien d'heures cette semaine").text.contains("bac"))
        XCTAssertFalse(ask("c'est quand la paie").text.contains("juin"))
    }
}
