import XCTest
@testable import PersonalLifeTracker

/// Regroupement et vérification quand le planning est connu. Semaine du 16 au 20 novembre 2026, heures de Paris.
final class SchedulePlaceMergeTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private let now: Date = makeDate(TestCalendar.paris, 2026, 11, 22, 12, 0)
    private let metersPerDegree: Double = 111_194.93

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        return makeDate(calendar, 2026, 11, day, hour, minute)
    }

    private func stop(north meters: Double, _ hours: [(from: Date, to: Date)]) -> DiscoveredPlace {
        let visits: [PlaceVisitObservation] = hours.map { (h: (from: Date, to: Date)) -> PlaceVisitObservation in
            return PlaceVisitObservation(arrival: h.from, departure: h.to, accuracy: 15)
        }
        return DiscoveredPlace(latitude: 48.85 + meters / metersPerDegree, longitude: 2.35, arrivals: visits.map { $0.arrival }, visits: visits)
    }

    private func place(north meters: Double, _ type: PlaceType, radius: Double = 100) -> PlaceSnapshot {
        return PlaceSnapshot(id: UUID(), name: "Boulot", type: type, latitude: 48.85 + meters / metersPerDegree, longitude: 2.35,
                             radius: radius, alsoWorksHere: false, sessionCount: 0)
    }

    private func plan(_ candidates: [DiscoveredPlace], places: [PlaceSnapshot] = [], kind: PlaceType?, sure: Bool = false) -> PlaceSuggestionPlan {
        return PlaceSuggestionMerge.plan(candidates: candidates, places: places, now: now, calendar: calendar, learnedDistance: nil,
                                         leaning: { (_: DiscoveredPlace) -> PlaceType? in return kind },
                                         isSure: { (_: DiscoveredPlace) -> Bool in return sure })
    }

    /// Bâtiments à 320 m, on passe de l'un à l'autre entre deux cours : un seul établissement. Sans ces trajets : deux.
    func testFarBuildingsJoinOnlyWhenYouWalkFromOneToTheOther() {
        let morning: DiscoveredPlace = stop(north: 0, [16, 17, 19].map { (from: at($0, 8), to: at($0, 12)) })
        let afternoon: DiscoveredPlace = stop(north: 320, [16, 17, 19].map { (from: at($0, 12, 10), to: at($0, 17)) })
        XCTAssertEqual(PlaceSuggestionMerge.switches(morning, afternoon), 3)
        XCTAssertEqual(plan([morning, afternoon], kind: .cours).suggestions.count, 1)
        let otherDays: DiscoveredPlace = stop(north: 320, [18, 20].map { (from: at($0, 8), to: at($0, 17)) })
        XCTAssertEqual(plan([morning, otherDays], kind: .cours).suggestions.count, 2)
        // Le même trajet entre le taf et le resto du midi ne les réunit pas.
        XCTAssertEqual(plan([morning, afternoon], kind: .taf).suggestions.count, 2)
    }

    /// Chez soi à 120 m du taf enregistré : jamais « agrandir le taf », même dans une grande zone.
    func testAHomeNextToWorkIsItsOwnPlace() {
        let home: DiscoveredPlace = stop(north: 120, [16, 17, 18].map { (from: at($0, 20), to: at($0 + 1, 7)) })
        let near: PlaceSuggestionPlan = plan([home], places: [place(north: 0, .taf)], kind: .domicile, sure: true)
        XCTAssertEqual(near.suggestions.count, 1)
        XCTAssertTrue(near.enlargements.isEmpty)
        XCTAssertEqual(plan([home], places: [place(north: 0, .taf, radius: 300)], kind: .domicile, sure: true).suggestions.count, 1)
        // Même type : c'est bien le même lieu.
        XCTAssertTrue(plan([home], places: [place(north: 0, .domicile, radius: 300)], kind: .domicile, sure: true).suggestions.isEmpty)
    }

    /// Un arrêt de bus ignoré à 100 m ne cache pas le taf prouvé par le planning.
    func testAnIgnoredNeighbourDoesNotHideAProvenPlace() {
        var bus: DiscoveredPlace = stop(north: 100, [16, 17].map { (from: at($0, 8), to: at($0, 8, 15)) })
        bus.dismissed = true
        let work: DiscoveredPlace = stop(north: 0, [16, 17, 18].map { (from: at($0, 9), to: at($0, 17)) })
        let busID: UUID = bus.id
        let result: PlaceSuggestionPlan = PlaceSuggestionMerge.plan(
            candidates: [bus, work], places: [], now: now, calendar: calendar, learnedDistance: nil,
            leaning: { (c: DiscoveredPlace) -> PlaceType? in return c.id == busID ? nil : .taf },
            isSure: { (c: DiscoveredPlace) -> Bool in return c.id != busID })
        XCTAssertEqual(result.suggestions.count, 1)
        XCTAssertTrue(plan([bus, work], kind: nil).suggestions.isEmpty)
    }

    /// Le seul lieu de taf enregistré ne voit aucun créneau, un arrêt à 600 m les voit tous : il est au mauvais endroit.
    func testAMisplacedWorkplaceIsMovedInOneTap() throws {
        let work: DiscoveredPlace = stop(north: 600, [16, 17, 18, 19].map { (from: at($0, 9), to: at($0, 17)) })
        let saved: PlaceSnapshot = place(north: 0, .taf)
        let schedule: SchedulePlaceContext = SchedulePlaceContext(shifts: [16, 17, 18, 19].map {
            SchedulePlaceShift(id: UUID(), start: at($0, 9), end: at($0, 17))
        })
        let problems: [PlaceAuditProblem] = PlaceSuggestionAudit.audit(
            places: [saved], candidates: [work], now: now, calendar: calendar, learnedDistance: nil,
            leaning: { (_: DiscoveredPlace) -> PlaceType? in return .taf }, isSure: { (_: DiscoveredPlace) -> Bool in return true },
            schedule: schedule)
        let problem: PlaceAuditProblem = try XCTUnwrap(problems.first)
        XCTAssertEqual(problem.message, "À 600 m de « Boulot » : 4 créneaux sur 4 correspondent.")
        guard case .movePlace(let shape, _) = problem.fix else { return XCTFail("\(problem.fix)") }
        XCTAssertEqual(shape.placeID, saved.id)
        XCTAssertEqual(shape.latitude, work.latitude, accuracy: 0.000_001)
    }

    func testAnswersStartWithTheGuess() {
        let decision: PlaceKindDecision = PlaceKindClassifier.decide(PlaceKindSignals(
            visits: [16, 17, 18].map { PlaceVisitObservation(arrival: at($0, 20), departure: at($0 + 1, 7), accuracy: 15) },
            calendar: calendar, now: now))
        XCTAssertEqual(PlaceSuggestionAnswer.answers(for: decision).map { $0.title }, ["Domicile", "Taf", "École", "Courses"])
        XCTAssertEqual(PlaceSuggestionAnswer.answers(for: nil).map { $0.title }, ["Taf", "École", "Domicile", "Courses"])
    }
}
