import XCTest
@testable import PersonalLifeTracker

/// Une phrase dite à Siri. Le 18 novembre 2026 est un mercredi.
final class SaidNoteTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { return makeDate(cal, 2026, 11, day, hour, minute) }

    private var facts: AppFacts {
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: at(17, 14), end: at(17, 20))]
        facts.shifts = [ShiftFact(start: at(20, 9), end: at(20, 12))]
        return facts
    }

    private func read(_ line: String) -> SaidNote? {
        return SaidNote.read(line, facts: facts, categories: ArgentExpensesData.defaultCategories, subjects: [], now: at(18, 12), calendar: cal)
    }

    func testOnePhraseNotesEverything() {
        XCTAssertEqual(read("samedi de 14 heures à 18 heures"), .slots([DateInterval(start: at(21, 14), end: at(21, 18))]))
        XCTAssertEqual(read("malade demain"), .leave(LeaveWish(first: at(19, 0), last: at(19, 0), kind: .sick)))
        XCTAssertEqual(read("maths exercice 12 pour jeudi"), .homework("maths exercice 12 pour jeudi"))
        XCTAssertEqual(read("rappelle-moi le contrôle de maths jeudi"), .homework("contrôle de maths jeudi"))
        XCTAssertEqual(read("parking 4 euros"), .expense(cents: 400, category: "Parking"))
        XCTAssertEqual(read("j'ai mangé pour 8 euros 50"), .expense(cents: 850, category: "Repas"))
        XCTAssertEqual(read("pourboire 14"), .tip(cents: 1400))
        guard case .groceries = read("ajoute du lait") else { return XCTFail("courses") }
        guard case .change(let change) = read("j'ai fini à 21 h 30 hier") else { return XCTFail("correction") }
        XCTAssertEqual(change.action, .setEnd(at(17, 21, 30)))
    }

    /// Une durée dite : le début ne change pas, celui de la session ou celui du créneau prévu.
    func testHoursDoneKeepTheStart() {
        func action(_ line: String, _ facts: AppFacts) -> VoiceChange.Action? {
            guard case .change(let change) = AskReading.correction(line, facts: facts, now: at(18, 12), calendar: cal) else { return nil }
            return change.action
        }
        XCTAssertEqual(action("j'ai fait 5h hier", facts), .setEnd(at(17, 19)))
        XCTAssertEqual(action("j'ai bossé que 3h30 hier", facts), .setEnd(at(17, 17, 30)))
        XCTAssertEqual(action("hier j'ai travaillé 4 heures et demie", facts), .setEnd(at(17, 18, 30)))
        var planned: AppFacts = AppFacts()
        planned.shifts = [ShiftFact(start: at(17, 14), end: at(17, 20))]
        XCTAssertEqual(action("j'ai fait 5h hier", planned), .create(start: at(17, 14), end: at(17, 19), activity: .work))
        for line in ["j'ai fait 5h hier", "j'ai fait 6h hier"] { XCTAssertNil(action(line, line.contains("6") ? facts : AppFacts()), line) }
        for line in ["j'ai fait 2h de maths hier", "j'ai fait 35h cette semaine", "j'ai bossé à 14h hier"] { XCTAssertNil(action(line, facts), line) }
    }

    func testAQuestionIsNotANote() {
        for line in ["combien je gagne samedi", "je bosse quand", "je bosse samedi ?", "combien j'ai fait hier", "bonjour", "mon prochain créneau", "quel jour je suis en congé", "120 euros"] {
            XCTAssertNil(read(line), line)
        }
    }

    func testItReadsBackWhatMatters() {
        XCTAssertEqual(read("malade demain")?.question(facts: facts, calendar: cal), "Maladie, jeudi 19 novembre. Je le note ?")
        XCTAssertEqual(read("vendredi 10h 13h")?.question(facts: facts, calendar: cal), "Vendredi 20 novembre, 10:00 à 13:00. Tu as déjà du taf à 09:00. Je l'ajoute ?")
        XCTAssertNil(read("ajoute du lait")?.question(facts: facts, calendar: cal))
        XCTAssertEqual(read("vendredi 9h 12h")?.isKnown(facts: facts, calendar: cal), true)
        XCTAssertEqual(read("vendredi 10h 13h")?.isKnown(facts: facts, calendar: cal), false)
    }
}
