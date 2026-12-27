import XCTest
@testable import PersonalLifeTracker

/// Trajet du réveil et des rappels de départ : ta durée, sinon Plans, sinon le vol d'oiseau.
final class HomeTravelTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc
    private let work: UUID = UUID()
    private var suite: String = ""
    private var memory: HomeTravelMemory = HomeTravelMemory()

    override func setUp() {
        super.setUp()
        let isolated = makeIsolatedDefaults()
        suite = isolated.name
        memory = HomeTravelMemory(defaults: isolated.defaults)
    }

    override func tearDown() {
        memory.defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    /// Environ 960 m à vol d'oiseau : un quart d'heure à pied.
    private func places(workLatitude: Double = 48.8086) -> [PlaceFact] {
        return [PlaceFact(name: "Domicile", type: .domicile, latitude: 48.8, longitude: 2.3),
                PlaceFact(id: work, name: "Magasin", type: .taf, latitude: workLatitude, longitude: 2.3)]
    }

    private func estimate(_ arrival: Date, places list: [PlaceFact]? = nil, settings: TravelSettings = TravelSettings()) -> TravelEstimate {
        return HomeTravel.estimate(to: work, arrival: arrival, places: list ?? places(), settings: settings, memory: memory, calendar: calendar)
    }

    private func trip(_ settings: TravelSettings = TravelSettings()) throws -> HomeTrip {
        return try XCTUnwrap(HomeTrip(to: work, places: places(), settings: settings))
    }

    func testWithoutPlansItIsTheStraightLineThenTheDefault() {
        let line: TravelEstimate = estimate(nov16(8, 0))
        XCTAssertEqual(line.source, .straightLine)
        XCTAssertEqual(TravelDepartureRules.minutesCeil(line.seconds), 15)
        XCTAssertEqual(estimate(nov16(8, 0), places: []), TravelEstimate(seconds: 20 * 60, source: .fallback))
    }

    func testPlansWinsAndTheClosestHourHelpsOffline() throws {
        memory.remember(seconds: 700, for: try trip(), arrival: nov16(6, 0), now: nov16(5, 0))
        memory.remember(seconds: 1100, for: try trip(), arrival: nov16(18, 0), now: nov16(5, 0))
        XCTAssertEqual(estimate(nov16(6, 0)), TravelEstimate(seconds: 700, source: .mapKit))
        let tomorrow: Date = nov16(17, 0).addingTimeInterval(86_400)
        XCTAssertEqual(estimate(tomorrow), TravelEstimate(seconds: 1100, source: .mapKit))
    }

    func testAMovedPlaceOrAnotherTransportForgetsPlans() throws {
        memory.remember(seconds: 700, for: try trip(), arrival: nov16(8, 0), now: nov16(5, 0))
        XCTAssertEqual(estimate(nov16(8, 0), places: places(workLatitude: 48.85)).source, .straightLine)
        var driving: TravelSettings = TravelSettings()
        driving.setMode(.driving, for: work)
        XCTAssertEqual(estimate(nov16(8, 0), settings: driving).source, .straightLine)
    }

    func testYourOwnDurationWinsUntilTheTransportChanges() throws {
        memory.remember(seconds: 700, for: try trip(), arrival: nov16(8, 0), now: nov16(5, 0))
        var settings: TravelSettings = TravelSettings()
        settings.setMinutes(35, for: work)
        XCTAssertEqual(estimate(nov16(8, 0), settings: settings), TravelEstimate(seconds: 35 * 60, source: .manual))
        settings.setNotify(true, for: work)
        XCTAssertEqual(settings.minutes(for: work), 35)
        settings.setMode(.transit, for: work)
        XCTAssertNil(settings.minutes(for: work))
        XCTAssertTrue(settings.notifies(for: work))
    }

    func testOnlyUnknownTripsAreAsked() throws {
        memory.remember(seconds: 700, for: try trip(), arrival: nov16(8, 0), now: nov16(5, 0))
        let home: PlaceFact = places()[0]
        let list: [PlaceFact] = [home, places()[1]]
        let arrivals: [(placeUID: UUID, date: Date)] = [(work, nov16(8, 0)), (work, nov16(14, 0)), (home.id, nov16(9, 0)), (UUID(), nov16(9, 0))]
        XCTAssertEqual(HomeTravel.missing(arrivals, places: list, settings: TravelSettings(), memory: memory).map { $0.date }, [nov16(14, 0)])
        var settings: TravelSettings = TravelSettings()
        settings.setMinutes(35, for: work)
        XCTAssertTrue(HomeTravel.missing(arrivals, places: list, settings: settings, memory: memory).isEmpty)
    }

    func testMarginIsShownApart() {
        let trip: TravelEstimate = TravelEstimate(seconds: 15 * 60, source: .mapKit)
        XCTAssertEqual(HomeTravel.detail(trip, mode: .walking, marginMinutes: 10), "15 min à pied, 10 min de marge")
        XCTAssertEqual(HomeTravel.detail(trip, mode: .transit, marginMinutes: 0), "15 min en transports")
    }

    /// Les réglages enregistrés avant cette version n'ont pas de durée.
    func testOlderSettingsStillOpen() throws {
        let old: Data = Data("{\"modeRaw\":\"driving\",\"notify\":true}".utf8)
        let decoded: PlaceTravelSetting = try JSONDecoder().decode(PlaceTravelSetting.self, from: old)
        XCTAssertEqual(decoded, PlaceTravelSetting(modeRaw: "driving", notify: true))
    }

    func testTheNextDepartureOfTheWeekIsKnownEarly() {
        let now: Date = Date(timeIntervalSince1970: 1_800_000_000)
        func shift(_ hours: Double, _ activity: ActivityType = .work) -> TravelShift {
            return TravelShift(id: UUID(), start: now.addingTimeInterval(hours * 3600), end: now.addingTimeInterval((hours + 4) * 3600), placeUID: UUID(), activity: activity)
        }
        let shifts: [TravelShift] = [shift(60), shift(30), shift(20, .shopping), shift(200)]
        XCTAssertNil(TravelDepartureRules.nextShift(shifts: shifts, now: now))
        XCTAssertEqual(TravelDepartureRules.nextShift(shifts: shifts, now: now, hours: TravelDepartureRules.laterHours), shifts[1])
        XCTAssertNil(TravelDepartureRules.nextShift(shifts: [shifts[3]], now: now, hours: TravelDepartureRules.laterHours))
    }

    func testDepartureNotificationText() {
        let cal: Calendar = TestCalendar.paris
        let start: Date = makeDate(cal, 2027, 1, 14, 9, 0)
        let leaving: Date = makeDate(cal, 2027, 1, 14, 8, 38)
        XCTAssertEqual(TravelDepartureRules.notificationBody(departure: leaving, travelSeconds: 720, shiftStart: start, activity: .work, calendar: cal),
                       "Faut y aller, il est 08:38. T'as 12 min de route, tu commences à 09:00.")
        XCTAssertEqual(TravelDepartureRules.notificationBody(departure: leaving, travelSeconds: 0, shiftStart: start, activity: .education, calendar: cal),
                       "Faut y aller, il est 08:38. Ton cours est à 09:00.")
        XCTAssertFalse(TravelDepartureRules.lateText(arrival: start, activity: .education, calendar: cal).contains("chef"))
    }
}
