import XCTest
@testable import PersonalLifeTracker

/// Présence au taf et planning. Semaine du 16 au 22 novembre 2026, heures de Paris.
final class SchedulePlaceRulesTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private let here: UUID = UUID()
    private let elsewhere: UUID = UUID()

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        return makeDate(calendar, 2026, 11, day, hour, minute)
    }

    private func shift(_ day: Int, _ from: Int, _ to: Int, id: UUID = UUID(), place: UUID? = nil, employer: UUID? = nil) -> SchedulePlaceShift {
        return SchedulePlaceShift(id: id, start: at(day, from), end: at(day, to), placeUID: place, employerUID: employer)
    }

    // MARK: Au taf sans créneau

    private func isUnplanned(_ start: Date, _ end: Date, _ shifts: [SchedulePlaceShift]) -> Bool {
        return SchedulePlaceReviewRules.isUnplanned(start: start, end: end, shifts: shifts, calendar: calendar)
    }

    func testPresenceOutsideEveryShiftIsUnplannedOnlyWhenTheWeekHasAPlanning() {
        let shifts: [SchedulePlaceShift] = [shift(18, 14, 22)]
        XCTAssertTrue(isUnplanned(at(20, 9), at(20, 13), shifts))
        XCTAssertFalse(isUnplanned(at(11, 9), at(11, 13), shifts))
        XCTAssertFalse(isUnplanned(at(20, 9), at(20, 13), []))
    }

    func testAShiftEvenPartlyWorkedOrAShortVisitIsNeverUnplanned() {
        let shifts: [SchedulePlaceShift] = [shift(18, 14, 22), SchedulePlaceShift(id: UUID(), start: at(19, 22), end: at(20, 6))]
        XCTAssertFalse(isUnplanned(at(18, 20), at(18, 23, 50), shifts))
        XCTAssertFalse(isUnplanned(at(20, 1), at(20, 7), shifts))
        XCTAssertFalse(isUnplanned(at(21, 9), at(21, 9, 50), shifts))
    }

    func testProposedHoursAreRoundedToFiveMinutes() {
        XCTAssertEqual(SchedulePlaceReviewRules.rounded(at(18, 14, 2)), at(18, 14))
        XCTAssertEqual(SchedulePlaceReviewRules.rounded(at(18, 17, 58)), at(18, 18))
    }

    // MARK: À quel lieu appartient un créneau

    func testShiftsFollowTheirPlaceThenTheirContractThenTheOnlyWorkplace() {
        let employer: UUID = UUID()
        let pinned: SchedulePlaceShift = shift(16, 9, 12, place: elsewhere)
        let contract: SchedulePlaceShift = shift(17, 9, 12, employer: employer)
        let free: SchedulePlaceShift = shift(18, 9, 12)
        let all: [SchedulePlaceShift] = [pinned, contract, free]
        let two: [SchedulePlaceShift] = SchedulePlaceReviewRules.shifts(for: here, among: all, workplaces: [here, elsewhere],
                                                                     employerPlaces: [employer: [here]])
        XCTAssertEqual(two.map { $0.id }, [contract.id])
        // Un seul lieu de taf : le créneau rattaché à un lieu qui n'existe plus lui revient aussi.
        let one: [SchedulePlaceShift] = SchedulePlaceReviewRules.shifts(for: here, among: all, workplaces: [here], employerPlaces: [:])
        XCTAssertEqual(one.count, 3)
    }

    // MARK: Journées de cours

    func testAClassDayGoesFromTheFirstToTheLastLesson() {
        let days: [SchedulePlaceClassDay] = SchedulePlaceRules.classDays([
            DateInterval(start: at(16, 14), end: at(16, 16)), DateInterval(start: at(16, 8), end: at(16, 10)),
            DateInterval(start: at(17, 9), end: at(17, 11))], calendar: calendar)
        XCTAssertEqual(days, [SchedulePlaceClassDay(start: at(16, 8), end: at(16, 16)),
                              SchedulePlaceClassDay(start: at(17, 9), end: at(17, 11))])
    }

    func testTheSameShiftImportedTwiceCountsOnce() {
        let context: SchedulePlaceContext = SchedulePlaceContext(shifts: [shift(16, 9, 17), shift(16, 9, 17)])
        let visit: PlaceVisitObservation = PlaceVisitObservation(arrival: at(16, 9), departure: at(16, 17), accuracy: 20)
        let match: SchedulePlaceMatch = SchedulePlaceRules.match(visits: [visit], context: context, now: at(22, 12), calendar: calendar)
        XCTAssertEqual(match.matched, 1)
        XCTAssertEqual(SchedulePlaceRules.shiftsText(match), "1 créneau sur 1 correspond")
    }

    // MARK: Courses dans son propre magasin

    private func visit(_ start: Date, minutes: Double, isShop: Bool) -> VisitContext {
        return VisitContext(placeKey: "magasin", placeType: .taf, alsoWorksHere: false, start: start, durationSeconds: minutes * 60,
                            plannedShifts: [VisitPlannedShift(start: at(18, 14), end: at(18, 22))], isShop: isShop)
    }

    func testAShortVisitOffShiftInTheShopYouWorkInIsShopping() {
        let habits: HabitModel = HabitModel()
        let shopping: ClassificationResult = VisitClassifier.classify(visit(at(20, 18), minutes: 12, isShop: true), habits: habits,
                                                                      now: at(20, 19), calendar: calendar)
        XCTAssertEqual(shopping.activity, .shopping)
        XCTAssertFalse(shopping.needsConfirmation)
        // Même durée juste avant le créneau, ou dans un bureau : c'est le taf.
        let early: ClassificationResult = VisitClassifier.classify(visit(at(18, 13, 40), minutes: 12, isShop: true), habits: habits,
                                                                   now: at(18, 15), calendar: calendar)
        XCTAssertEqual(early.activity, .work)
        let office: ClassificationResult = VisitClassifier.classify(visit(at(20, 18), minutes: 12, isShop: false), habits: habits,
                                                                    now: at(20, 19), calendar: calendar)
        XCTAssertEqual(office.activity, .work)
    }

    // MARK: Noms et passages

    func testFreeNameNeverCollides() {
        XCTAssertEqual(PlaceIdentityRules.freeName("Taf", address: nil, existing: []), "Taf")
        XCTAssertEqual(PlaceIdentityRules.freeName("Taf", address: "4 rue des Tilleuls, Villeneuve", existing: ["taf"]), "Taf, 4 rue des Tilleuls")
        XCTAssertEqual(PlaceIdentityRules.freeName("Taf", address: nil, existing: ["Taf", "Taf 2"]), "Taf 3")
    }

    func testKnownVisitsMergeOverlapsAndForgetDeletedPlaces() {
        var history: PlaceIdentityHistory = PlaceIdentityHistory()
        let now: Date = at(22, 12)
        history.record(placeID: here, visit: PlaceVisitObservation(arrival: at(18, 20), departure: at(19, 2), accuracy: 30), now: now)
        history.record(placeID: here, visit: PlaceVisitObservation(arrival: at(19, 1), departure: at(19, 7), accuracy: 20), now: now)
        XCTAssertEqual(history.observations(here), [PlaceVisitObservation(arrival: at(18, 20), departure: at(19, 7), accuracy: 20)])
        history.keepOnly([elsewhere])
        XCTAssertTrue(history.observations(here).isEmpty)
    }
}
