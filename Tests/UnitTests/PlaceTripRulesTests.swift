import XCTest
@testable import PersonalLifeTracker

/// En vacances, l'app ne demande pas de ranger chaque endroit.
final class PlaceTripRulesTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris

    private func day(_ month: Int, _ day: Int, _ hour: Int) -> Date { return makeDate(calendar, 2026, month, day, hour, 0) }

    private func place(_ type: PlaceType, _ latitude: Double, _ longitude: Double) -> PlaceSnapshot {
        return PlaceSnapshot(id: UUID(), name: type.title, type: type, latitude: latitude, longitude: longitude, radius: 100,
                             alsoWorksHere: false, sessionCount: 0)
    }

    private func stop(_ latitude: Double, _ longitude: Double, _ arrivals: [Date]) -> DiscoveredPlace {
        return DiscoveredPlace(latitude: latitude, longitude: longitude, arrivals: arrivals, visits: [], context: nil)
    }

    func testAwayNeedsAnAnchorAndADistance() {
        let work: PlaceSnapshot = place(.taf, 48.85, 2.35)
        XCTAssertTrue(PlaceTripRules.isAway(latitude: 43.3, longitude: 5.37, places: [work]))
        XCTAssertFalse(PlaceTripRules.isAway(latitude: 48.6, longitude: 2.3, places: [work]))
        XCTAssertFalse(PlaceTripRules.isAway(latitude: 43.3, longitude: 5.37, places: []), "aucun lieu : rien à comparer")
        XCTAssertFalse(PlaceTripRules.isAway(latitude: 43.3, longitude: 5.37, places: [place(.courses, 48.85, 2.35)]))
    }

    func testOneTripAsksNothingButComingBackDoes() {
        let home: PlaceSnapshot = place(.domicile, 48.85, 2.35)
        let now: Date = day(8, 20, 12)
        let week: DiscoveredPlace = stop(43.3, 5.37, [day(8, 10, 22), day(8, 11, 22), day(8, 17, 22)])
        XCTAssertTrue(PlaceTripRules.isTripStop(week, places: [home], now: now))
        let near: DiscoveredPlace = stop(48.86, 2.36, [day(8, 10, 22)])
        XCTAssertFalse(PlaceTripRules.isTripStop(near, places: [home], now: now))
        let month: DiscoveredPlace = stop(43.3, 5.37, [day(7, 28, 22), day(8, 19, 22)])
        XCTAssertFalse(PlaceTripRules.isTripStop(month, places: [home], now: now), "trois semaines : ce n'est plus un voyage")
    }

    func testARefusedHomeIsNotAskedAgainForAMonth() {
        func lesson(chosen: String?, suggested: String?, _ date: Date) -> PlaceKindLesson {
            return PlaceKindLesson(key: "k", latitude: 43.3, longitude: 5.37, chosen: chosen, suggested: suggested, patternKey: nil, date: date)
        }
        let now: Date = day(8, 20, 12)
        XCTAssertTrue(PlaceTripRules.refusedHome([lesson(chosen: nil, suggested: "domicile", day(8, 10, 22))], now: now))
        XCTAssertFalse(PlaceTripRules.refusedHome([lesson(chosen: nil, suggested: "domicile", day(7, 1, 22))], now: now))
        XCTAssertFalse(PlaceTripRules.refusedHome([lesson(chosen: "sortie", suggested: "domicile", day(8, 10, 22))], now: now))
        XCTAssertFalse(PlaceTripRules.refusedHome([lesson(chosen: nil, suggested: "taf", day(8, 10, 22))], now: now))
    }
}
