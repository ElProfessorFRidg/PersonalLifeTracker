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

    /// Arrivé en avance puis supprimée à la main : la sortie ne la ramène pas. Venu du taf d'à côté : les minutes communes ne comptent qu'une fois.
    func testADeletedDayStaysDeleted() {
        let plan: [ShiftFact] = [shift(nov16(9, 0, 0), nov16(17, 0, 0))]
        XCTAssertNil(DetectionPlanning.recoveredStart(left: nov16(17, 5, 0), observed: nil, shifts: plan, sessions: [], starts: [nov16(8, 50, 0)]))
        XCTAssertEqual(DetectionPlanning.recoveredStart(left: nov16(17, 5, 0), observed: nil, shifts: plan, sessions: [(nov16(6, 0, 0), nov16(9, 10, 0))], starts: []),
                       nov16(9, 10, 0))
        XCTAssertNil(DetectionPlanning.recoveredStart(left: nov16(17, 5, 0), observed: nil, shifts: plan, sessions: [(nov16(6, 0, 0), nov16(9, 20, 0))], starts: []))
    }

    /// Le GPS saute dix minutes après la suppression : rien ne revient. Vraiment parti, ou un autre créneau commence : ça repart.
    func testAGPSJumpDoesNotBringADeletedSessionBack() {
        func removed(exit: Date, stops: [Date] = [], next: Date? = nil, at now: Date) -> Bool {
            return DetectionPlanning.wasRemovedOnSite(deletedStart: nov16(9, 0, 0), stops: stops, lastExit: exit, nextShift: next, now: now)
        }
        XCTAssertTrue(removed(exit: nov16(11, 0, 0), at: nov16(11, 10, 0)))
        XCTAssertFalse(removed(exit: nov16(11, 0, 0), at: nov16(11, 20, 0)))
        XCTAssertFalse(removed(exit: nov16(11, 0, 0), stops: [nov16(11, 0, 0)], at: nov16(11, 10, 0)))
        XCTAssertFalse(removed(exit: nov16(11, 0, 0), next: nov16(11, 15, 0), at: nov16(11, 10, 0)))
        XCTAssertFalse(DetectionPlanning.wasRemovedOnSite(deletedStart: nil, stops: [], lastExit: nov16(11, 0, 0), nextShift: nil, now: nov16(11, 10, 0)))
    }

    /// Une heure pour manger : le matin et l'après-midi suivent ensemble le créneau. Trois heures : c'est autre chose.
    func testALongLunchStillFollowsThePlanning() {
        let day: ShiftFact = shift(nov16(9, 0, 0), nov16(17, 0, 0))
        func follows(_ out: Date, _ back: Date, end: Date) -> Bool {
            return DetectionPlanning.followsTogether([DateInterval(start: back, end: end), DateInterval(start: nov16(8, 58, 0), end: out)], slot: day)
        }
        XCTAssertTrue(follows(nov16(12, 0, 0), nov16(13, 2, 0), end: nov16(17, 5, 0)))
        XCTAssertFalse(follows(nov16(12, 0, 0), nov16(15, 0, 0), end: nov16(17, 5, 0)))
        XCTAssertFalse(follows(nov16(12, 0, 0), nov16(13, 2, 0), end: nov16(16, 0, 0)))
        XCTAssertFalse(DetectionPlanning.followsTogether([DateInterval(start: nov16(8, 58, 0), end: nov16(17, 5, 0))], slot: day))
    }

    /// « Oui » à l'arrivée ne ferme que l'arrivée. Une réponse après la fin vaut pour toute la session.
    func testAnsweringTheArrivalLeavesTheEndOpen() {
        let isolated: (defaults: UserDefaults, name: String) = makeIsolatedDefaults()
        defer { isolated.defaults.removePersistentDomain(forName: isolated.name) }
        let memory: PlannedConfirmation = PlannedConfirmation(defaults: isolated.defaults)
        let id: UUID = UUID()
        memory.noteAnswer(id, isRunning: true)
        XCTAssertEqual(memory.answeredArrivalID, id)
        memory.noteAnswer(UUID(), isRunning: false)
        XCTAssertEqual(memory.answeredArrivalID, id)
        memory.noteAnswer(id, isRunning: false)
        XCTAssertNil(memory.answeredArrivalID)
    }
}
