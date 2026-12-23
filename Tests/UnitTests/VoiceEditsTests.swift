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

    /// Dire sa pause ne touche jamais aux heures de la session.
    func testPausesKeepTheSession() {
        XCTAssertEqual(parse("j'étais en pause de 16h à 16h20"), .pause(start: nov17(16, 0), end: nov17(16, 20)))
        XCTAssertEqual(parse("j'ai mangé de 12h à 12h30 hier"), .pause(start: nov16(12, 0), end: nov16(12, 30)))
        XCTAssertEqual(parse("j'ai pris 30 minutes de pause hier"), .pause(start: nov16(10, 45), end: nov16(11, 15)))
        XCTAssertNil(parse("j'ai fini ma pause à 16h"))
        XCTAssertNil(parse("en pause depuis 16h"))
        XCTAssertNil(parse("pause de 8h à 9h"))
        XCTAssertEqual(parse("hier de 9h à 14h, pause de 30 min"), .setRange(start: nov16(9, 0), end: nov16(14, 0)))
        // « 14h pause » n'est pas 14 heures de pause.
        XCTAssertEqual(parse("hier 9h-14h pause de 30 min"), .setRange(start: nov16(9, 0), end: nov16(14, 0)))
        XCTAssertEqual(parse("ajoute 1h de pause"), .pause(start: nov17(15, 35), end: nov17(16, 35)))
    }

    func testOtherWaysToSayTheEndOrTheStart() {
        XCTAssertEqual(parse("je suis resté jusqu'à 19h"), .setEnd(nov17(19, 0)))
        XCTAssertEqual(parse("fin 18h45"), .setEnd(nov17(18, 45)))
        XCTAssertEqual(parse("je suis là depuis 13h45"), .setStart(nov17(13, 45)))
        XCTAssertEqual(parse("j'ai bossé de 14 à 18h30"), .setRange(start: nov17(14, 0), end: nov17(18, 30)))
    }

    func testTheNamedDayIsTheRightOne() {
        // Mardi 17 : « mardi dernier » est le 10, « ce matin » n'est pas la session de 14 h.
        XCTAssertEqual(parse("mardi dernier de 10h à 14h"), .create(start: makeDate(calendar, 2026, 11, 10, 10, 0), end: makeDate(calendar, 2026, 11, 10, 14, 0), activity: .work))
        XCTAssertNil(parse("annule la session de ce matin"))
        XCTAssertEqual(parse("annule la session d'hier matin"), .delete)
    }

    func testWritesANoteWithoutSayingAjoute() {
        XCTAssertEqual(parse("Note : inventaire"), .note("inventaire"))
        XCTAssertEqual(parse("note que c'était un remplacement"), .note("c'était un remplacement"))
    }
}
