import XCTest
@testable import PersonalLifeTracker

/// « Tout confirmer », double toucher, lieu proposé au démarrage.
final class SessionConfirmRulesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func pending(_ start: Date, _ end: Date?, chosenStart: Date? = nil, chosenEnd: Date? = nil,
                         unpaid: [BreakInterval] = []) -> PendingSession {
        return PendingSession(id: UUID(), start: start, end: end, chosenStart: chosenStart, chosenEnd: chosenEnd, unpaid: unpaid, calendar: cal)
    }

    // MARK: Double toucher

    func testTapGateRefusesASecondTapTooClose() {
        var gate: TapGate = TapGate()
        XCTAssertTrue(gate.accepts(now: nov16(8, 0, 0)))
        XCTAssertFalse(gate.accepts(now: nov16(8, 0, 0).addingTimeInterval(0.3)))
        XCTAssertTrue(gate.accepts(now: nov16(8, 0, 1)))
    }

    func testTapGateCanBeReadWithoutClosingAndSurvivesAClockSetBack() {
        var gate: TapGate = TapGate()
        XCTAssertTrue(gate.isOpen(now: nov16(8, 0)))
        XCTAssertTrue(gate.accepts(now: nov16(8, 0)), "lire la porte ne la ferme pas")
        XCTAssertFalse(gate.isOpen(now: nov16(8, 0).addingTimeInterval(0.5)))
        XCTAssertTrue(gate.accepts(now: nov16(7, 0)), "une horloge reculée ne bloque pas les boutons")
    }

    // MARK: Tout confirmer

    func testTwoWaysWhenFullHoursAndExactDiffer() {
        // 7:56 à 12:03 : 4 h pleines, 4 h 07 exactes.
        let list: [SessionConfirmBatch] = SessionConfirmRules.batches([pending(nov16(7, 56), nov16(12, 3))], base: .fullHours)
        XCTAssertEqual(list.map { $0.kind }, [.fullHours, .exact])
        XCTAssertEqual(list.map { $0.seconds }, [4 * 3600, 4 * 3600 + 7 * 60])
        XCTAssertEqual(list.first?.title, "Heures pleines, 4 h")
        XCTAssertEqual(list.last?.title, "Heures exactes, 4 h 07")
    }

    func testOneWayWhenBothCountTheSame() {
        let list: [SessionConfirmBatch] = SessionConfirmRules.batches([pending(nov16(8, 0), nov16(12, 0))], base: .fullHours)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list.first?.seconds, 4 * 3600)
        XCTAssertTrue(SessionConfirmRules.batches([], base: .fullHours).isEmpty)
    }

    func testExactBaseOffersOnlyExactAndFreezesNothing() {
        let list: [SessionConfirmBatch] = SessionConfirmRules.batches([pending(nov16(7, 56), nov16(12, 3))], base: .exact)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list.first?.seconds, 4 * 3600 + 7 * 60)
        XCTAssertNil(list.first?.confirmations.first?.chosenStart)
        XCTAssertNil(list.first?.confirmations.first?.chosenEnd)
    }

    func testHoursAlreadyChosenAreKept() {
        // Arrivée 8:30 comptée 9:00 à la main : aucune des deux façons ne doit y revenir.
        let s: PendingSession = pending(nov16(8, 30), nov16(12, 0), chosenStart: nov16(9, 0), chosenEnd: nov16(12, 0))
        let full: SessionConfirmation = SessionConfirmRules.confirmation(for: s, kind: .fullHours, base: .fullHours)
        let exact: SessionConfirmation = SessionConfirmRules.confirmation(for: s, kind: .exact, base: .fullHours)
        XCTAssertEqual(full.chosenStart, nov16(9, 0))
        XCTAssertEqual(full.seconds, 3 * 3600)
        XCTAssertEqual(exact, full)
    }

    func testRunningArrivalIsConfirmedWithoutHours() {
        let s: PendingSession = pending(nov16(7, 56), nil)
        let c: SessionConfirmation = SessionConfirmRules.confirmation(for: s, kind: .fullHours, base: .fullHours)
        XCTAssertEqual(c, SessionConfirmation(id: s.id, chosenStart: nil, chosenEnd: nil, seconds: 0))
    }

    func testDoubtfulHourIsSettledByBothWays() {
        // Départ 12:30, en zone de doute.
        let s: PendingSession = pending(nov16(8, 0), nov16(12, 30))
        for kind in [SessionQuickAnswer.Kind.fullHours, .exact] {
            let c: SessionConfirmation = SessionConfirmRules.confirmation(for: s, kind: kind, base: .fullHours)
            XCTAssertFalse(SessionDurations.hasUnresolvedDoubt(start: s.start, end: nov16(12, 30), chosenStart: c.chosenStart,
                                                               chosenEnd: c.chosenEnd, calendar: cal), "\(kind)")
        }
    }

    func testBatchAddsSessionsAndRemovesUnpaidBreaks() {
        let lunch: BreakInterval = BreakInterval(start: nov16(10, 0), end: nov16(10, 30))
        let list: [SessionConfirmBatch] = SessionConfirmRules.batches([pending(nov16(8, 0), nov16(12, 0), unpaid: [lunch]),
                                                                       pending(nov17(8, 0), nov17(10, 0))], base: .fullHours)
        XCTAssertEqual(list.first?.confirmations.count, 2)
        XCTAssertEqual(list.first?.seconds, 5 * 3600 + 30 * 60)
    }

    // MARK: Juste passé

    func testPassingByIsOfferedForADetectedVisit() {
        XCTAssertEqual(PassedByRules.title(activity: .work, source: .gps, start: nov16(18, 13), end: nov16(18, 21)), "Juste passé")
        XCTAssertEqual(PassedByRules.title(activity: .education, source: .gps, start: nov16(18, 13), end: nov16(18, 21)), "Juste passé")
        XCTAssertTrue(PassedByRules.isShort(start: nov16(18, 13), end: nov16(18, 21)))
    }

    func testALongVisitIsNotPassingBy() {
        XCTAssertEqual(PassedByRules.title(activity: .work, source: .gps, start: nov16(18, 0), end: nov16(19, 0)), "Pas bossé")
        XCTAssertEqual(PassedByRules.title(activity: .education, source: .gps, start: nov16(8, 0), end: nov16(12, 0)), "Pas en cours")
        XCTAssertFalse(PassedByRules.isShort(start: nov16(18, 0), end: nov16(19, 0)))
    }

    func testARunningOrHandWrittenSessionIsNotPassingBy() {
        XCTAssertNil(PassedByRules.title(activity: .work, source: .gps, start: nov16(18, 13), end: nil))
        XCTAssertNil(PassedByRules.title(activity: .work, source: .manual, start: nov16(18, 13), end: nov16(18, 21)))
        XCTAssertFalse(PassedByRules.isShort(start: nov16(18, 13), end: nil))
    }

    func testTwoPassagesTeachALimitAndAKeptShortSessionCancelsIt() {
        XCTAssertNil(PassedByRules.passageLimit(passed: [480], kept: []))
        XCTAssertEqual(PassedByRules.passageLimit(passed: [480, 600], kept: [14_400]), 900)
        XCTAssertEqual(PassedByRules.passageLimit(passed: [3000, 3300], kept: []), PassedByRules.longestPassage)
        XCTAssertNil(PassedByRules.passageLimit(passed: [480, 600], kept: [700]), "une session aussi courte a déjà compté ici")
        XCTAssertNil(PassedByRules.passageLimit(passed: [14_400, 18_000], kept: []), "« Pas bossé » n'est pas un passage")
    }

    func testTheJournalLineGivesBackItsMinutes() {
        let id: UUID = UUID()
        let line: String = PassedByRules.detail(seconds: 500, sessionID: id)
        XCTAssertEqual(PassedByRules.seconds(inDetail: line), 480)
        XCTAssertEqual(DataTrustRules.sessionID(inDetail: line), id)
        XCTAssertEqual(DataTrustRules.readable(line), "8 min, retiré par toi")
        XCTAssertNil(PassedByRules.seconds(inDetail: "Comme prévu au planning"))
    }

    // MARK: Lieu au démarrage

    func testShopWhereYouWorkIsOfferedForWork() {
        XCTAssertTrue(StartRules.accepts(type: .taf, alsoWorksHere: false, activity: .work))
        XCTAssertTrue(StartRules.accepts(type: .courses, alsoWorksHere: true, activity: .work))
        XCTAssertFalse(StartRules.accepts(type: .courses, alsoWorksHere: false, activity: .work))
        XCTAssertFalse(StartRules.accepts(type: .courses, alsoWorksHere: true, activity: .education))
    }

    func testPlaceFollowsTheLastOneThenTheOnlyOne() {
        let a: UUID = UUID()
        let b: UUID = UUID()
        XCTAssertEqual(StartRules.place(last: b, candidates: [a, b]), b)
        XCTAssertEqual(StartRules.place(last: b, candidates: [a]), a, "le dernier lieu a été supprimé")
        XCTAssertNil(StartRules.place(last: nil, candidates: [a, b]), "deux lieux possibles : on ne devine pas")
        XCTAssertNil(StartRules.place(last: a, candidates: []))
    }
}
