import XCTest
@testable import PersonalLifeTracker

/// L'arrivée ou le départ que la zone a raté, quand iOS livre la vraie heure plus tard.
final class LateHoursTests: XCTestCase {
    private func shift(_ from: Date, _ to: Date) -> ShiftFact {
        return ShiftFact(start: from, end: to, activity: .work)
    }

    /// iOS livre l'heure d'arrivée ou de départ après coup : elle passe avant le planning, et suffit sans planning.
    func testAnHourDeliveredLateBeatsThePlan() {
        let slot: ShiftFact = shift(nov16(10, 0, 0), nov16(18, 0, 0))
        func start(_ observed: Date, slot: ShiftFact? = nil, lastEnd: Date? = nil) -> Date? {
            return DetectionPlanning.missedStart(seenAt: nov16(14, 5, 0), slot: slot, lastEnd: lastEnd, observed: observed)
        }
        XCTAssertEqual(start(nov16(9, 56, 0)), nov16(9, 56, 0))
        XCTAssertEqual(start(nov16(10, 20, 0), slot: slot), nov16(10, 20, 0))
        // Trop proche, avant une session déjà finie, ou bien avant le créneau : elle ne compte pas.
        XCTAssertNil(start(nov16(14, 2, 0)))
        XCTAssertNil(start(nov16(9, 56, 0), lastEnd: nov16(13, 0, 0)))
        XCTAssertEqual(start(nov16(7, 0, 0), slot: slot), nov16(10, 0, 0))

        func end(_ observed: Date?) -> Date { return DetectionPlanning.missedEnd(start: nov16(9, 58, 0), seenGoneAt: nov16(18, 40, 0), slot: slot, observed: observed) }
        XCTAssertEqual(end(nov16(18, 12, 0)), nov16(18, 12, 0))
        XCTAssertEqual(end(nov16(9, 0, 0)), nov16(18, 0, 0))
        // Midi : une pause, pas la fin de la journée.
        XCTAssertEqual(end(nov16(12, 0, 0)), nov16(18, 0, 0))
        XCTAssertEqual(end(nil), nov16(18, 0, 0))
    }

    /// L'heure proposée se corrige, sauf si tu l'as changée entre-temps ou si l'écart n'apprend rien.
    func testAGuessGivesWayToTheRealHour() {
        let guess: GuessedHour = GuessedHour(sessionID: UUID(), isEnd: false, proposed: nov16(10, 0, 0), seenAt: nov16(14, 5, 0))
        XCTAssertEqual(DetectionPlanning.corrected(guess, current: nov16(10, 0, 0), better: nov16(9, 48, 0)), nov16(9, 48, 0))
        XCTAssertNil(DetectionPlanning.corrected(guess, current: nov16(9, 30, 0), better: nov16(9, 48, 0)))
        XCTAssertNil(DetectionPlanning.corrected(guess, current: nov16(10, 0, 0), better: nov16(9, 57, 0)))
        XCTAssertNil(DetectionPlanning.corrected(guess, current: nov16(10, 0, 0), better: nov16(14, 30, 0)))
        XCTAssertNil(DetectionPlanning.corrected(guess, current: nov16(10, 0, 0), better: nil))
    }

    /// Seule la sortie a été vue : l'arrivée d'iOS d'abord, sinon le créneau, et jamais deux fois la même journée.
    func testADaySeenOnlyAtItsEnd() {
        let plan: [ShiftFact] = [shift(nov16(14, 0, 0), nov16(18, 0, 0))]
        func start(_ left: Date, observed: Date? = nil, sessions: [(start: Date, end: Date?)] = [], starts: [Date] = []) -> Date? {
            return DetectionPlanning.recoveredStart(left: left, observed: observed, shifts: plan, sessions: sessions, starts: starts)
        }
        XCTAssertEqual(start(nov16(18, 6, 0), observed: nov16(13, 52, 0)), nov16(13, 52, 0))
        XCTAssertEqual(start(nov16(18, 6, 0)), nov16(14, 0, 0))
        // Sans rien pour le dire : trop tard, trop court, déjà noté, ou effacé à la main.
        XCTAssertNil(start(nov16(21, 0, 0)))
        XCTAssertNil(start(nov16(14, 5, 0)))
        XCTAssertNil(start(nov16(18, 6, 0), sessions: [(nov16(14, 2, 0), nov16(17, 50, 0))]))
        XCTAssertNil(start(nov16(18, 6, 0), starts: [nov16(14, 2, 0)]))
        XCTAssertEqual(start(nov16(18, 6, 0), sessions: [(nov16(8, 0, 0), nov16(12, 0, 0))]), nov16(14, 0, 0))
    }
}
