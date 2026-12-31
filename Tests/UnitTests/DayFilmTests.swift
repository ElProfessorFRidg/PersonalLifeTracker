import XCTest
@testable import PersonalLifeTracker

final class DayFilmTests: XCTestCase {
    private let shop: PlaceFact = PlaceFact(name: "Magasin", latitude: 48.80, longitude: 2.30)
    private let school: PlaceFact = PlaceFact(name: "Fac", latitude: 48.86, longitude: 2.36)
    private let market: PlaceFact = PlaceFact(name: "Marché", latitude: 48.8601, longitude: 2.3601)

    private func session(_ place: PlaceFact?, _ start: Date, _ end: Date?, _ activity: ActivityType = .work) -> SessionFact {
        return SessionFact(activity: activity, start: start, end: end, placeID: place?.id)
    }

    private func film(_ sessions: [SessionFact], now: Date) -> DayFilm? {
        return DayFilm.make(day: nov17(12, 0), sessions: sessions, places: [shop, school, market], now: now, calendar: TestCalendar.utc)
    }

    func testTheDotFollowsTheDay() throws {
        let day: DayFilm = try XCTUnwrap(film([session(school, nov17(8, 0), nov17(12, 0), .education), session(shop, nov17(13, 0), nov17(16, 0)),
                                               session(school, nov17(20, 0), nov17(21, 0), .education)], now: nov17(23, 0)))
        XCTAssertEqual(day.spots.map { $0.name }, ["Fac", "Magasin"])
        XCTAssertEqual(day.moment(at: 7), .before(spot: 0))
        XCTAssertEqual(day.moment(at: 9), .at(spot: 0))
        XCTAssertEqual(day.moment(at: 12.5), .moving(from: 0, to: 1, share: 0.5, isKnown: true))
        XCTAssertEqual(day.moment(at: 18), .moving(from: 1, to: 0, share: 0.5, isKnown: false), "4 h de trou : on ne sait pas")
        XCTAssertEqual(day.moment(at: 22), .after(spot: 0))
        XCTAssertEqual(day.caption(at: 9), "Fac")
        XCTAssertEqual(day.caption(at: 12.5), "En route : Magasin")
        XCTAssertEqual(day.caption(at: 18), "Entre deux")
        XCTAssertEqual(day.share(of: 0, at: 10), 0.4, accuracy: 0.001, "2 h sur les 5 passées à la fac")
        XCTAssertEqual(day.legs(at: 12).count, 0)
        XCTAssertEqual(day.legs(at: 22).count, 2)
        XCTAssertEqual(day.opening, 7.5)
    }

    func testTheTotalCountsEachHourOnce() throws {
        XCTAssertEqual(try XCTUnwrap(film([session(shop, nov17(9, 0), nov17(12, 30)), session(shop, nov17(13, 0), nov17(16, 0))], now: nov17(23, 0))).minutes, 390)
        XCTAssertEqual(try XCTUnwrap(film([session(school, nov17(8, 0), nov17(12, 0), .education), session(shop, nov17(11, 0), nov17(13, 0))], now: nov17(23, 0))).minutes, 300)
        XCTAssertEqual(try XCTUnwrap(film([session(school, nov17(8, 0), nov17(12, 0), .education), session(shop, nov17(9, 0), nov17(10, 0))], now: nov17(23, 0))).minutes, 240)
    }

    func testNorthIsUpAndPlacesNeverOverlap() throws {
        let day: DayFilm = try XCTUnwrap(film([session(shop, nov17(8, 0), nov17(9, 0)), session(school, nov17(10, 0), nov17(11, 0)),
                                               session(market, nov17(12, 0), nov17(13, 0))], now: nov17(23, 0)))
        XCTAssertGreaterThan(day.spots[0].y, day.spots[1].y, "Le magasin est au sud")
        XCTAssertLessThan(day.spots[0].x, day.spots[1].x)
        for a in 0..<3 {
            XCTAssertTrue((0...1).contains(day.spots[a].x) && (0...1).contains(day.spots[a].y))
            for b in 0..<a {
                let gap: Double = (pow(day.spots[a].x - day.spots[b].x, 2) + pow(day.spots[a].y - day.spots[b].y, 2)).squareRoot()
                XCTAssertGreaterThan(gap, DayFilm.closest * 0.8)
            }
        }
    }

    func testOnePlaceStaysInTheMiddleAndNoPlaceMakesNoFilm() throws {
        let one: DayFilm = try XCTUnwrap(film([session(shop, nov17(8, 0), nil)], now: nov17(10, 0)))
        XCTAssertEqual(one.spots[0].x, 0.5)
        XCTAssertEqual(one.stays, [DayFilm.Stay(spot: 0, from: 8, to: 10)])
        XCTAssertNil(film([session(nil, nov17(8, 0), nov17(9, 0))], now: nov17(10, 0)))
        XCTAssertNil(film([], now: nov17(10, 0)))
    }

    func testANightStartsAtMidnight() throws {
        let night: DayFilm = try XCTUnwrap(film([session(shop, nov16(22, 0), nov17(6, 0))], now: nov17(10, 0)))
        XCTAssertEqual(night.stays, [DayFilm.Stay(spot: 0, from: 0, to: 6)])
        XCTAssertEqual(night.opening, 0)
    }

    func testDaysGoFromOneToTheNextWithSomethingIn() {
        let starts: [Date] = [nov16(9, 0), nov16(20, 0)]
        func next(_ day: Date, _ step: Int) -> Date? {
            return ReplayRules.neighbour(of: day, step: step, starts: starts, now: nov17(10, 0), calendar: TestCalendar.utc)
        }
        XCTAssertEqual(next(nov17(10, 0), -1), nov16(0, 0))
        XCTAssertEqual(next(nov16(12, 0), 1), nov17(0, 0), "Aujourd'hui, même vide")
        XCTAssertNil(next(nov16(12, 0), -1))
        XCTAssertNil(next(nov17(10, 0), 1))
    }

    /// En très grand texte, trois lieux voisins : chaque nom reste lisible et dans le cadre.
    func testNamesNeverCoverEachOther() {
        let frame: CGSize = CGSize(width: 361, height: 300)
        let points: [CGPoint] = [CGPoint(x: 175, y: 46), CGPoint(x: 284, y: 66), CGPoint(x: 128, y: 238)]
        let plates: [CGRect] = DayFilm.plates(points: points, sizes: [CGSize(width: 180, height: 32), CGSize(width: 180, height: 32), CGSize(width: 165, height: 32)], frame: frame)
        XCTAssertEqual(plates.count, 3)
        for a in plates.indices {
            XCTAssertTrue(CGRect(origin: .zero, size: frame).contains(plates[a]), "\(plates[a])")
            for b in plates.indices where b > a { XCTAssertFalse(plates[a].intersects(plates[b]), "\(plates[a]) \(plates[b])") }
        }
        XCTAssertEqual(DayFilm.plates(points: [CGPoint(x: 180, y: 100)], sizes: [CGSize(width: 80, height: 20)], frame: frame), [CGRect(x: 140, y: 129, width: 80, height: 20)])
    }
}
