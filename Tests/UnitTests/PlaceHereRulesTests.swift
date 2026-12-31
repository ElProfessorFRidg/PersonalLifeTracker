import XCTest
@testable import PersonalLifeTracker

/// L'endroit où tu es : lu une fois, confirmé ou non, déjà connu ou nouveau.
/// Distances construites à la main : 1 degré de latitude = 111 194,93 m.
final class PlaceHereRulesTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    /// Lundi 23 novembre 2026, 15:00.
    private let now: Date = makeDate(TestCalendar.paris, 2026, 11, 23, 15, 0)
    private let metersPerDegree: Double = 111_194.93
    private let baseLatitude: Double = 48.85
    private let longitude: Double = 2.35

    private func latitude(north meters: Double) -> Double { return baseLatitude + meters / metersPerDegree }

    private func fix(north meters: Double = 0, accuracy: Double = 12, speed: Double = -1, secondsAgo: TimeInterval = 5) -> PlaceFix {
        return PlaceFix(latitude: latitude(north: meters), longitude: longitude, accuracy: accuracy, speed: speed,
                        date: now.addingTimeInterval(-secondsAgo))
    }

    private func arrival(north meters: Double = 0, accuracy: Double = 30, hoursAgo: Double = 1) -> PlaceArrival {
        return PlaceArrival(latitude: latitude(north: meters), longitude: longitude, accuracy: accuracy,
                            date: now.addingTimeInterval(-hoursAgo * 3600))
    }

    private func here(north meters: Double = 0, accuracy: Double = 12) -> PlaceHere {
        return PlaceHere(latitude: latitude(north: meters), longitude: longitude, accuracy: accuracy, since: nil, isSeenNow: true)
    }

    private func place(north meters: Double, radius: Double = 100) -> PlaceSnapshot {
        return PlaceSnapshot(id: UUID(), name: "Supérette du Canal", type: .taf, latitude: latitude(north: meters), longitude: longitude,
                             radius: radius, alsoWorksHere: false, sessionCount: 0)
    }

    private func stop(north meters: Double, dismissed: Bool = false, visited: Bool = true) -> DiscoveredPlace {
        let first: Date = makeDate(calendar, 2026, 11, 19, 9, 0)
        let visit: PlaceVisitObservation = PlaceVisitObservation(arrival: first, departure: first.addingTimeInterval(7200), accuracy: 20)
        var made: DiscoveredPlace = DiscoveredPlace(latitude: latitude(north: meters), longitude: longitude,
                                                    arrivals: visited ? [first] : [], visits: visited ? [visit] : nil)
        made.dismissed = dismissed
        return made
    }

    // MARK: Position

    func testNothingKnownGivesNoPlace() {
        XCTAssertNil(PlaceHereRules.here(fix: nil, arrival: nil, now: now))
    }

    func testFreshFixIsWhereYouAre() {
        let result: PlaceHere? = PlaceHereRules.here(fix: fix(), arrival: nil, now: now)
        XCTAssertEqual(result, here())
    }

    func testOldVagueOrInvalidFixIsNotUsed() {
        XCTAssertNil(PlaceHereRules.here(fix: fix(secondsAgo: 601), arrival: nil, now: now))
        XCTAssertNil(PlaceHereRules.here(fix: fix(accuracy: 66), arrival: nil, now: now))
        XCTAssertNil(PlaceHereRules.here(fix: fix(accuracy: -1), arrival: nil, now: now))
        XCTAssertNotNil(PlaceHereRules.here(fix: fix(accuracy: 65, secondsAgo: 600), arrival: nil, now: now))
    }

    func testMovingMeansNoPlaceEvenAfterAnArrival() {
        XCTAssertNil(PlaceHereRules.here(fix: fix(speed: 9), arrival: arrival(), now: now))
        XCTAssertNotNil(PlaceHereRules.here(fix: fix(speed: 1.2), arrival: nil, now: now))
    }

    func testFixAtTheArrivalGivesTheHourAndTheBestPosition() {
        let result: PlaceHere? = PlaceHereRules.here(fix: fix(north: 20, accuracy: 12), arrival: arrival(accuracy: 30), now: now)
        XCTAssertEqual(result, PlaceHere(latitude: latitude(north: 20), longitude: longitude, accuracy: 12,
                                         since: makeDate(calendar, 2026, 11, 23, 14, 0), isSeenNow: true))
    }

    func testFixFarFromTheArrivalForgetsTheArrival() {
        let result: PlaceHere? = PlaceHereRules.here(fix: fix(north: 400), arrival: arrival(), now: now)
        XCTAssertEqual(result, here(north: 400))
    }

    func testArrivalAloneIsNotConfirmedAndExpiresAfterADay() {
        let result: PlaceHere? = PlaceHereRules.here(fix: nil, arrival: arrival(hoursAgo: 2), now: now)
        XCTAssertEqual(result?.isSeenNow, false)
        XCTAssertEqual(result?.since, makeDate(calendar, 2026, 11, 23, 13, 0))
        XCTAssertNil(PlaceHereRules.here(fix: nil, arrival: arrival(hoursAgo: 25), now: now))
        XCTAssertNil(PlaceHereRules.here(fix: nil, arrival: arrival(hoursAgo: -1), now: now))
    }

    // MARK: Déjà connu ?

    func testInsideASavedPlaceIsSaved() {
        XCTAssertEqual(PlaceHereRules.spot(here(), places: [place(north: 105)], suggestions: [], stops: []), .saved)
    }

    func testAwayFromSavedPlacesIsNew() {
        XCTAssertEqual(PlaceHereRules.spot(here(), places: [place(north: 600)], suggestions: [], stops: []), .new)
        XCTAssertEqual(PlaceHereRules.spot(here(), places: [], suggestions: [], stops: []), .new)
    }

    func testSuggestionAtTheSameSpotIsReused() {
        let known: DiscoveredPlace = stop(north: 20)
        XCTAssertEqual(PlaceHereRules.spot(here(), places: [], suggestions: [known], stops: [known]), .suggested(known.id))
    }

    func testBuildingInsideAMergedSuggestionPointsToTheSuggestion() {
        let building: DiscoveredPlace = stop(north: 10)
        var merged: DiscoveredPlace = stop(north: 110)
        merged.mergedIDs = [merged.id, building.id]
        XCTAssertEqual(PlaceHereRules.spot(here(), places: [], suggestions: [merged], stops: [building]), .suggested(merged.id))
    }

    func testIgnoredStopIsNotProposedAgain() {
        XCTAssertEqual(PlaceHereRules.spot(here(), places: [], suggestions: [], stops: [stop(north: 15, dismissed: true)]), .ignored)
    }

    func testStopKnownButNotYetSuggestedIsNew() {
        XCTAssertEqual(PlaceHereRules.spot(here(), places: [], suggestions: [], stops: [stop(north: 15, visited: false)]), .new)
    }

    func testNearestStopWinsAndFarOnesAreLeftOut() {
        let far: DiscoveredPlace = stop(north: 300)
        let close: DiscoveredPlace = stop(north: 8)
        let next: DiscoveredPlace = stop(north: 25)
        XCTAssertEqual(PlaceHereRules.nearest(here(), in: [far, next, close])?.id, close.id)
        XCTAssertNil(PlaceHereRules.nearest(here(), in: [far]))
    }

    /// Deux zones te couvrent : c'est celle où tu es le plus au cœur.
    func testSavedPlaceIsTheOneAroundYou() {
        let home: PlaceSnapshot = place(north: 20)
        let beside: PlaceSnapshot = place(north: 90)
        XCTAssertEqual(PlaceHereRules.savedPlace(here(), places: [beside, home]), home.id)
        XCTAssertNil(PlaceHereRules.savedPlace(here(), places: [place(north: 400)]))
    }

    // MARK: Type que l'heure laisse penser

    func testShiftInProgressSuggestsWorkEvenJustBeforeItStarts() {
        let shift: SchedulePlaceShift = SchedulePlaceShift(id: UUID(), start: makeDate(calendar, 2026, 11, 23, 15, 10),
                                                           end: makeDate(calendar, 2026, 11, 23, 19, 0))
        let schedule: SchedulePlaceContext = SchedulePlaceContext(shifts: [shift])
        XCTAssertEqual(PlaceHereRules.guess(schedule: schedule, now: now, calendar: calendar), .taf)
        XCTAssertNil(PlaceHereRules.guess(schedule: schedule, now: makeDate(calendar, 2026, 11, 23, 14, 30), calendar: calendar))
        XCTAssertNil(PlaceHereRules.guess(schedule: schedule, now: makeDate(calendar, 2026, 11, 23, 19, 0), calendar: calendar))
    }

    func testClassInProgressSuggestsSchool() {
        let day: SchedulePlaceClassDay = SchedulePlaceClassDay(start: makeDate(calendar, 2026, 11, 23, 8, 0),
                                                               end: makeDate(calendar, 2026, 11, 23, 17, 0))
        XCTAssertEqual(PlaceHereRules.guess(schedule: SchedulePlaceContext(classDays: [day]), now: now, calendar: calendar), .cours)
    }

    func testNightSuggestsHomeAndAfternoonNothing() {
        let empty: SchedulePlaceContext = SchedulePlaceContext()
        XCTAssertEqual(PlaceHereRules.guess(schedule: empty, now: makeDate(calendar, 2026, 11, 23, 22, 0), calendar: calendar), .domicile)
        XCTAssertEqual(PlaceHereRules.guess(schedule: empty, now: makeDate(calendar, 2026, 11, 24, 6, 59), calendar: calendar), .domicile)
        XCTAssertNil(PlaceHereRules.guess(schedule: empty, now: makeDate(calendar, 2026, 11, 24, 7, 0), calendar: calendar))
        XCTAssertNil(PlaceHereRules.guess(schedule: empty, now: now, calendar: calendar))
    }
}
