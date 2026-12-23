import XCTest
@testable import PersonalLifeTracker

final class SessionChoiceRulesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func choices(_ start: Date, _ end: Date, base: CalculationBase = .fullHours, unpaid: [BreakInterval] = []) -> [SessionChoice] {
        return SessionChoiceRules.choices(start: start, end: end, base: base, unpaid: unpaid, calendar: cal)
    }

    func testDoubtGivesFullThenExact() {
        let list: [SessionChoice] = choices(nov16(12, 4), nov16(12, 29))
        XCTAssertEqual(list.map { $0.answer.kind }, [.fullHours, .exact])
        XCTAssertEqual(list.map { $0.countedSeconds }, [3600, 1500])
    }

    /// 14:00 à 18:00 en heures pleines, 14:28 à 18:03 en exact, 30 min de pause non payée retirées des deux.
    func testUnpaidBreakIsRemovedFromBothAnswers() {
        let pause: BreakInterval = BreakInterval(start: nov16(16, 0), end: nov16(16, 30))
        let list: [SessionChoice] = choices(nov16(14, 28), nov16(18, 3), unpaid: [pause])
        XCTAssertEqual(list.map { $0.countedSeconds }, [12_600, 11_100])
    }

    func testExactBaseGivesOneAnswer() {
        XCTAssertEqual(choices(nov16(12, 4), nov16(12, 29), base: .exact).map { $0.answer.kind }, [.exact])
    }

    /// 12:02 à 12:10 s'arrondit à 12:00 des deux côtés : zéro n'est pas une réponse.
    func testAnswerThatCountsZeroIsNotOffered() {
        XCTAssertEqual(choices(nov16(12, 2), nov16(12, 10)).map { $0.answer.kind }, [.exact])
        XCTAssertEqual(choices(nov16(12, 2), nov16(12, 10)).first?.countedSeconds, 480)
    }

    func testCurrentAnswerFollowsTheStoredChoice() {
        let start: Date = nov16(14, 28)
        let end: Date = nov16(18, 3)
        let list: [SessionChoice] = choices(start, end)
        func current(_ chosenStart: Date?, _ chosenEnd: Date?) -> SessionQuickAnswer.Kind? {
            return SessionChoiceRules.current(in: list, start: start, end: end, chosenStart: chosenStart, chosenEnd: chosenEnd,
                                              base: .fullHours, calendar: cal)?.answer.kind
        }
        XCTAssertNil(current(nil, nil))
        XCTAssertEqual(current(nov16(14, 0), nil), .fullHours)
        XCTAssertEqual(current(start, end), .exact)
        XCTAssertNil(current(nov16(15, 0), nil))
    }

    func testFractionStaysBetweenZeroAndOne() {
        XCTAssertEqual(SessionChoiceRules.fraction(start: nov16(18, 0), plannedEnd: nov16(21, 0), now: nov16(19, 30)), 0.5, accuracy: 0.0001)
        XCTAssertEqual(SessionChoiceRules.fraction(start: nov16(18, 0), plannedEnd: nov16(21, 0), now: nov16(22, 0)), 1)
        XCTAssertEqual(SessionChoiceRules.fraction(start: nov16(18, 0), plannedEnd: nov16(18, 0), now: nov16(18, 0)), 1)
    }

    func testLastAnswerIsRemembered() {
        let isolated = makeIsolatedDefaults()
        defer { isolated.defaults.removePersistentDomain(forName: isolated.name) }
        let memory: SessionAnswerMemory = SessionAnswerMemory(defaults: isolated.defaults)
        XCTAssertNil(memory.last)
        memory.remember(.exact)
        XCTAssertEqual(memory.last, .exact)
    }

    /// 4 h à 12 € brut, sans convention ni prime : 48 € brut. Ratio net de 80 % : 38,40 €.
    func testNetOfOneSession() {
        let id: UUID = UUID()
        var job: ArgentJob = ArgentJob()
        job.rates = [PayRateEntry(effectiveDate: nov16(0, 0), hourlyGross: 12)]
        job.sessions = [PaySessionInput(id: id, start: nov16(8, 0), end: nov16(12, 0), isConfirmed: false),
                        PaySessionInput(start: nov17(8, 0), end: nov17(10, 0))]
        var config: ArgentConfig = ArgentConfig()
        config.netRatio = Decimal(80) / 100
        func net(_ uid: UUID, _ job: ArgentJob) -> Int? {
            return SessionPayRules.netCents(sessionID: uid, chosenStart: nil, chosenEnd: nil, job: job, config: config,
                                            base: .fullHours, now: nov17(20, 0), calendar: cal)
        }
        XCTAssertEqual(net(id, job), 3840)
        XCTAssertNil(net(UUID(), job))
        job.rates = []
        XCTAssertNil(net(id, job))
    }

    // MARK: Heures du planning

    private func planned(_ from: Date, _ to: Date) -> ShiftFact { return ShiftFact(start: from, end: to) }

    /// Arrivé 9:28 et parti 17:40 pour un créneau 9:30 à 17:00 : le planning donne 7 h 30, ni l'arrondi ni l'exact.
    func testPlanningComesFirstWhenItCountsAnotherDuration() {
        let start: Date = nov16(9, 28, 0)
        let end: Date = nov16(17, 40, 0)
        let list: [SessionChoice] = SessionChoiceRules.choices(start: start, end: end, base: .fullHours, unpaid: [],
                                                               planned: planned(nov16(9, 30, 0), nov16(17, 0, 0)), calendar: TestCalendar.utc)
        XCTAssertEqual(list.first?.answer.kind, .planned)
        XCTAssertEqual(list.first?.countedSeconds, 27_000)
        XCTAssertEqual(list.count, 3)
    }

    func testPlanningIsNotOfferedTwiceNorAgainstAClearHour() {
        // Même durée que les heures pleines : inutile.
        let same: [SessionChoice] = SessionChoiceRules.choices(start: nov16(9, 58, 0), end: nov16(18, 20, 0), base: .fullHours, unpaid: [],
                                                               planned: planned(nov16(10, 0, 0), nov16(18, 0, 0)), calendar: TestCalendar.utc)
        XCTAssertFalse(same.contains(where: { $0.answer.kind == .planned }))
        // 17:58 est une heure claire : 18:00 est retenu, le planning de 17:30 ne peut pas l'être.
        let clear: [SessionChoice] = SessionChoiceRules.choices(start: nov16(9, 58, 0), end: nov16(17, 58, 0), base: .fullHours, unpaid: [],
                                                                planned: planned(nov16(10, 0, 0), nov16(17, 30, 0)), calendar: TestCalendar.utc)
        XCTAssertFalse(clear.contains(where: { $0.answer.kind == .planned }))
        let exact: [SessionChoice] = SessionChoiceRules.choices(start: nov16(9, 28, 0), end: nov16(17, 40, 0), base: .exact, unpaid: [],
                                                                planned: planned(nov16(9, 30, 0), nov16(17, 0, 0)), calendar: TestCalendar.utc)
        XCTAssertEqual(exact.map { $0.answer.kind }, [.exact])
    }
}
