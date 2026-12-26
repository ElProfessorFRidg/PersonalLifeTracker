import XCTest
@testable import PersonalLifeTracker

/// Une session et son créneau : le bon, même quand deux créneaux se suivent.
final class ShiftChainTests: XCTestCase {
    private var cal: Calendar {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? .current
        c.firstWeekday = 2
        return c
    }

    private func at(_ h: Int, _ m: Int = 0, day: Int = 16) -> Date {
        return cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: h, minute: m)) ?? Date(timeIntervalSince1970: 0)
    }

    private func work(_ from: Date, _ to: Date, place: UUID? = nil) -> ShiftFact {
        return ShiftFact(start: from, end: to, activity: .work, placeID: place)
    }

    private func session(_ from: Date, _ to: Date?) -> SessionFact {
        return SessionFact(activity: .work, start: from, end: to)
    }

    func testBackToBackShiftsAreOnePresence() {
        let list: [ShiftFact] = ShiftChain.merged([work(at(14), at(18)), work(at(10), at(14)), work(at(20), at(22))])
        XCTAssertEqual(list.map { $0.start }, [at(10), at(20)])
        XCTAssertEqual(list.map { $0.end }, [at(18), at(22)])
        let twoSites: [ShiftFact] = ShiftChain.merged([work(at(10), at(14), place: UUID()), work(at(14), at(18), place: UUID())])
        XCTAssertEqual(twoSites.count, 2)
        XCTAssertEqual(ShiftChain.merged([work(at(22), at(0, day: 17)), work(at(0, day: 17), at(6, day: 17))]).count, 1, "nuit coupée à minuit")
    }

    func testPlannedEndIsTheRightOne() {
        let split: [ShiftFact] = [work(at(10), at(14)), work(at(14), at(18))]
        XCTAssertEqual(DaySummary.plannedEnd(sessionStart: at(13, 58), activity: .work, shifts: split), at(18))
        XCTAssertEqual(DaySummary.plannedEnd(sessionStart: at(10), activity: .work, shifts: split), at(18))
        XCTAssertEqual(DetectionPlanning.slot(arrival: at(10), activity: .work, placeID: nil, shifts: split)?.end, at(18))
        let pause: [ShiftFact] = [work(at(10), at(14)), work(at(15), at(19))]
        XCTAssertEqual(DaySummary.plannedEnd(sessionStart: at(13, 50), activity: .work, shifts: pause), at(19))
        XCTAssertEqual(DaySummary.plannedEnd(sessionStart: at(12), activity: .work, shifts: pause), at(14))
        XCTAssertNil(DaySummary.plannedEnd(sessionStart: at(5, 33), activity: .work, shifts: [work(at(18), at(21))]))
    }

    func testAnEarlySessionIsNotTheEveningShift() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [session(at(5, 33), nil)]
        facts.shifts = [work(at(18), at(21))]
        let rows: [QuoDayRow] = QuoDayStory.agenda(day: at(0), facts: facts, now: at(6, 47), calendar: cal)
        XCTAssertEqual(rows.map { $0.status }, ["En cours", "À venir"])
        facts.sessions = [session(at(17, 20), nil)]
        XCTAssertEqual(QuoDayStory.agenda(day: at(0), facts: facts, now: at(17, 30), calendar: cal).map { $0.status }, ["En cours, fin prévue 21:00"])
    }

    func testTwoMinutesIntoTheNextShiftDoNotCount() {
        let first: ShiftFact = work(at(10), at(14), place: UUID())
        let second: ShiftFact = work(at(14), at(18), place: UUID())
        let s: SessionFact = session(at(9, 58), at(14, 2))
        XCTAssertEqual(ShiftChain.slot(for: s, in: [first, second], now: at(20))?.end, at(14))
        XCTAssertFalse(ShiftChain.covers(s, second, now: at(20)))
        XCTAssertTrue(ShiftChain.covers(session(at(18), at(18, 7)), work(at(18), at(21)), now: at(20)), "session courte dans son créneau")
        XCTAssertFalse(ShiftChain.covers(session(at(18), nil), ShiftFact(start: at(18), end: at(21), activity: .education), now: at(20)))
    }

    func testWhenDoIFinishCountsBothShifts() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [work(at(10), at(14)), work(at(14), at(18))]
        let answer: String = AskRules.answer("je finis à quelle heure ?", facts: facts, now: at(11), calendar: cal, netRatio: 0.79, payday: nil, money: { "\($0)" }).text
        XCTAssertTrue(answer.contains("18:00"), answer)
    }

    func testStayingThroughTheBreakReachesTheSecondPart() {
        let split: [ShiftFact] = [work(at(10), at(14)), work(at(15), at(19))]
        func end(_ now: Date) -> Date? { return DaySummary.plannedEnd(sessionStart: at(9, 55), activity: .work, shifts: split, now: now) }
        XCTAssertEqual(end(at(12)), at(14))
        XCTAssertEqual(end(at(14, 30)), at(14), "pendant la coupure, la question reste utile")
        XCTAssertEqual(end(at(15, 30)), at(19))
        XCTAssertNil(DaySummary.overdueEnd(start: at(9, 55), activity: .work, shifts: split, now: at(16)))
        let left: ShiftFact? = DetectionPlanning.slot(arrival: at(9, 55), activity: .work, placeID: nil, shifts: split, leaving: at(19, 4))
        XCTAssertEqual(left?.end, at(19))
        XCTAssertTrue(left.map { DetectionPlanning.follows(start: at(9, 55), end: at(19, 4), slot: $0) } ?? false)
        XCTAssertEqual(DetectionPlanning.slot(arrival: at(9, 55), activity: .work, placeID: nil, shifts: split, leaving: at(14, 3))?.end, at(14))
    }

    func testTheEmployerIsTheOneOfTheShiftReallyWorked() {
        let bakery: UUID = UUID()
        let shop: UUID = UUID()
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: at(10), end: at(14), activity: .work, employerID: bakery, note: "Caisse"),
                        ShiftFact(start: at(14), end: at(18), activity: .work, employerID: shop, note: "Rayon")]
        let found: UUID? = ContratWork.employerID(of: session(at(13, 55), at(18)), facts: facts, placeMemory: [:], now: at(20), calendar: cal)
        XCTAssertEqual(found, shop)
        XCTAssertEqual(ShiftChain.merged(facts.shifts).count, 2, "deux employeurs, deux présences")
        let roles: [ShiftFact] = [ShiftFact(start: at(10), end: at(14), note: "Caisse"), ShiftFact(start: at(14), end: at(18), note: "Rayon")]
        XCTAssertEqual(ShiftChain.merged(roles).count, 1)
    }

    func testEndPredictionReadsTheWholeDay() {
        let shifts: [ShiftFact] = [work(at(10), at(14)), work(at(14), at(18))]
        let done: SessionFact = SessionFact(activity: .work, start: at(9, 58), end: at(18, 12), isConfirmed: true)
        XCTAssertEqual(HorEndRules.samples(shifts: shifts, sessions: [done], now: at(20), calendar: cal).map { $0.deltaMinutes }, [12])
    }

    func testAForgottenDayIsOneEntry() {
        let day: [ShiftFact] = [work(at(10), at(14)), work(at(14), at(18))]
        let both: ShiftFact? = SessionRules.forgottenShift(shifts: day, others: [], now: at(21))
        XCTAssertEqual(both?.start, at(10))
        XCTAssertEqual(both?.end, at(18))
        let noted: SessionInterval = SessionInterval(start: at(10), end: at(14))
        XCTAssertEqual(SessionRules.forgottenShift(shifts: day, others: [noted], now: at(21))?.start, at(14), "la moitié déjà notée reste notée")
        let lessons: [ShiftFact] = [ShiftFact(start: at(8), end: at(9), activity: .education, note: "Maths"),
                                    ShiftFact(start: at(9), end: at(10), activity: .education, note: "Histoire"),
                                    ShiftFact(start: at(10), end: at(11), activity: .education, note: EcoleClasses.revisionNote)]
        XCTAssertEqual(ShiftChain.merged(lessons).map { $0.end }, [at(10), at(11)])
    }

    func testGoingHomeMessageKnowsWhenYouFinish() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [work(at(18), at(21))]
        facts.sessions = [session(at(17, 56), nil)]
        let end: Date? = QuoTravelRules.leaving(facts: facts, now: at(19), calendar: cal)
        XCTAssertEqual(end, at(21))
        XCTAssertEqual(QuoTravelRules.homeMessage(minutes: 20, now: at(19), leaving: end, calendar: cal), "Je finis à 21:00, j'arrive vers 21:20 (environ 20 min).")
        XCTAssertNil(QuoTravelRules.leaving(facts: facts, now: at(20, 55), calendar: cal), "presque fini : tu pars")
        XCTAssertNil(QuoTravelRules.leaving(facts: AppFacts(), now: at(19), calendar: cal))
    }

    func testOneDepartureForAWholeSchoolDay() {
        let school: UUID = UUID()
        let shop: UUID = UUID()
        let hours: [(Int, Int)] = [(8, 9), (9, 10), (10, 12), (14, 16)]
        let classes: [ClassSlot] = hours.map { ClassSlot(subject: "Maths", start: at($0.0), end: at($0.1), placeUID: school) }
        var facts: AppFacts = AppFacts()
        facts.shifts = [work(at(18), at(20), place: shop), work(at(20), at(22), place: shop)]
        let trips: [TravelShift] = EcoleClasses.travelShifts(facts: facts, classes: classes)
        XCTAssertEqual(trips.map { $0.start }, [at(8), at(18)])
        XCTAssertEqual(trips.map { $0.end }, [at(16), at(22)])
        let late: [ClassSlot] = [(8, 10), (15, 17)].map { ClassSlot(subject: "Maths", start: at($0.0), end: at($0.1), placeUID: school) }
        XCTAssertEqual(EcoleClasses.travelShifts(facts: AppFacts(), classes: late).count, 2, "cinq heures de trou : tu es rentré")
    }
}
