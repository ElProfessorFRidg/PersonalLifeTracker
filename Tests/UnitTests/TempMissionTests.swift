import XCTest
@testable import PersonalLifeTracker

/// Des missions d'intérim qui se suivent, dans des endroits différents : 4 au 8 janvier, puis 18 au 22.
final class TempMissionTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private let first: PlaceFact = PlaceFact(name: "Entrepôt", type: .taf, latitude: 48.90, longitude: 2.35)
    private let second: PlaceFact = PlaceFact(name: "Usine", type: .taf, latitude: 48.95, longitude: 2.35)
    private let agency: UUID = UUID()

    private func at(_ day: Int, _ hour: Int = 0) -> Date { return makeDate(cal, 2027, 1, day, hour, 0) }

    private var facts: AppFacts {
        func mission(_ from: Int, _ to: Int, _ place: PlaceFact) -> ContractFact {
            return ContractFact(kind: .interim, start: at(from), end: at(to), weeklyHours: 35, employerID: agency, employerName: "Agence", placeIDs: [place.id])
        }
        let slots: [ShiftFact] = (4...8).map { ShiftFact(start: at($0, 7), end: at($0, 14), placeID: first.id) } + (18...22).map { ShiftFact(start: at($0, 13), end: at($0, 20), placeID: second.id) }
        return AppFacts(places: [first, second], shifts: slots, contracts: [mission(4, 8, first), mission(18, 22, second)])
    }

    private func reason(_ day: Int) -> String? { return JobHunt.lastPay(facts.contracts, now: at(day, 10), calendar: cal)?.reason }

    func testAMissionThatHasNotStartedDoesNotEnd() {
        XCTAssertNil(reason(3))
        XCTAssertNil(reason(5))
        XCTAssertEqual(reason(7), "Ta mission finit demain")
        XCTAssertEqual(reason(8), "Ta mission finit aujourd'hui")
        XCTAssertEqual(reason(12), "Mission finie le vendredi 8 janvier")
        XCTAssertNil(reason(18), "La nouvelle est en cours")
        XCTAssertNil(JobHunt.lastEnd(facts.contracts, now: at(12, 10), calendar: cal), "La suite est signée")
        let long: ContractFact = ContractFact(kind: .cdd, start: makeDate(cal, 2026, 10, 1, 0, 0), end: at(31))
        XCTAssertEqual(JobHunt.lastPay([long], now: at(12, 10), calendar: cal)?.reason, "Ton contrat finit dans 19 jours")
    }

    /// Le planning montre la mission d'après : ses dates et son lieu sont déjà remplis.
    func testTheNextMissionFillsItself() {
        var known: AppFacts = facts
        known.contracts.removeLast()
        let found: ContractContinuation.Found? = ContractContinuation.find(facts: known, now: at(12, 10), calendar: cal)
        XCTAssertEqual(found?.isMission, true)
        XCTAssertEqual(found?.placeID, second.id)
        let old: ContractDraft = ContractDraft(kind: .interim, startDate: at(4), endDate: at(8), weeklyHours: 35, hourlyGrossRate: 12.5)
        let next: ContractDraft = ContractRules.missionDraft(from: old, firstWork: found?.firstWork, lastWork: found?.lastWork, now: at(12, 10), calendar: cal)
        XCTAssertEqual(next.startDate, at(18))
        XCTAssertEqual(next.endDate, at(22))
        XCTAssertEqual(next.weeklyHours, 35)
        XCTAssertNil(ContractContinuation.find(facts: facts, now: at(12, 10), calendar: cal), "Déjà notée")
        let free: ContractDraft = ContractRules.missionDraft(from: old, firstWork: nil, lastWork: nil, now: at(12, 10), calendar: cal)
        XCTAssertEqual(free.startDate, at(12))
        XCTAssertEqual(free.endDate, at(16))
    }

    func testAShortMissionDoesNotEndSoonOnItsFirstDay() {
        func status(_ day: Int) -> ContractStatus { return ContractRules.status(start: at(4), end: at(8), trialEnd: nil, now: at(day, 10), calendar: cal) }
        XCTAssertEqual(status(4), .ongoing)
        XCTAssertEqual(status(6), .endingSoon)
        XCTAssertEqual(status(9), .ended)
    }

    /// Même agence, autre endroit : c'est un premier jour, chez celui où tu vas.
    func testEachMissionHasItsFirstDay() {
        XCTAssertEqual(NewJobDay.of(facts, now: at(3, 18), calendar: cal), .eve(at: "07:00", place: "Entrepôt"))
        XCTAssertEqual(NewJobDay.of(facts, now: at(17, 18), calendar: cal), .eve(at: "13:00", place: "Usine"))
    }
}
