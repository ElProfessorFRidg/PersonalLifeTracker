import XCTest
@testable import PersonalLifeTracker

/// « Ajoute 30 minutes », « enlève 20 minutes hier », « note : inventaire ».
final class VoiceEditsTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc

    private func parse(_ text: String) -> VoiceChange.Action? {
        var facts: AppFacts = AppFacts()
        let yesterday: SessionFact = SessionFact(activity: .work, start: nov16(9, 0), end: nov16(13, 0))
        let today: SessionFact = SessionFact(activity: .work, start: nov17(14, 0), end: nov17(18, 10))
        facts.sessions = [yesterday, today]
        guard case .change(let change) = VoiceRules.parse(text, facts: facts, now: nov17(20, 0), calendar: calendar) else { return nil }
        return change.action
    }

    func testAddsOrRemovesMinutes() {
        XCTAssertEqual(parse("Ajoute 30 minutes"), .setEnd(nov17(18, 40)))
        XCTAssertEqual(parse("rajoute-moi une demi-heure"), .setEnd(nov17(18, 40)))
        // Retirer des minutes ne supprime pas la session.
        XCTAssertEqual(parse("Enlève 20 minutes hier"), .setEnd(nov16(12, 40)))
        XCTAssertEqual(parse("Enlève la session d'hier"), .delete)
        XCTAssertEqual(parse("Ajoute cours ce matin de 8h à 11h"), .create(start: nov17(8, 0), end: nov17(11, 0), activity: .education))
    }

    func testWritesANoteWithoutSayingAjoute() {
        XCTAssertEqual(parse("Note : inventaire"), .note("inventaire"))
        XCTAssertEqual(parse("note que c'était un remplacement"), .note("c'était un remplacement"))
    }
}
