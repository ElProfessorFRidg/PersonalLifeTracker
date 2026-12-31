import XCTest
@testable import PersonalLifeTracker

/// « Tu y es depuis … » sans attendre la visite d'iOS. 1 degré de latitude = 111 194,93 m.
final class PlaceStayTests: XCTestCase {
    /// Partir après cette heure-là ne contredit pas ce qu'on savait avant.
    func testWhatWasKnownThen() {
        let at: Date = Date(timeIntervalSince1970: 1_800_000_000)
        let left: PlaceStayTrack = PlaceStayTrack(stay: nil, awayAt: at)
        XCTAssertNil(PlaceStayRules.known(left, at: at).awayAt)
        XCTAssertEqual(PlaceStayRules.known(left, at: at.addingTimeInterval(60)).awayAt, at)
    }

    private let calendar: Calendar = TestCalendar.paris

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 23) -> Date { return makeDate(calendar, 2026, 11, day, hour, minute) }

    private func fix(_ date: Date, north meters: Double = 0, accuracy: Double = 15, speed: Double = -1) -> PlaceFix {
        return PlaceFix(latitude: 48.85 + meters / 111_194.93, longitude: 2.35, accuracy: accuracy, speed: speed, date: date)
    }

    private func track(_ fixes: [PlaceFix], from start: PlaceStayTrack = PlaceStayTrack()) -> PlaceStayTrack {
        return fixes.reduce(start) { (t: PlaceStayTrack, f: PlaceFix) -> PlaceStayTrack in PlaceStayRules.adding(f, to: t) }
    }

    private func text(_ track: PlaceStayTrack, now: Date, arrival: PlaceArrival? = nil, north meters: Double = 0) -> String? {
        return PlaceHereRules.here(fix: fix(now, north: meters), arrival: arrival, track: track, now: now)
            .map { PlacePassageText.presence($0, now: now, calendar: calendar) }
    }

    func testSeenElsewhereJustBefore() {
        let known: PlaceStayTrack = track([fix(at(14, 10), north: 3000), fix(at(14, 28)), fix(at(16), north: 10)])
        XCTAssertEqual(text(known, now: at(17, 5)), "Tu y es depuis environ 14:28")
    }

    func testFirstPositionHereIsOnlyAFloor() {
        let known: PlaceStayTrack = track([fix(at(9), north: 3000), fix(at(14, 28))])
        XCTAssertEqual(text(known, now: at(17, 5)), "Tu y es depuis au moins 14:28")
        XCTAssertEqual(text(track([fix(at(14, 28))]), now: at(17, 5)), "Tu y es depuis au moins 14:28")
        XCTAssertEqual(text(track([fix(at(18, 20, day: 21))]), now: at(17, 5)), "Tu y es depuis au moins samedi 21 novembre, 18:20")
    }

    /// L'onglet ouvert pour la première fois ici : on sait au moins quand tu as quitté l'autre lieu.
    func testJustOpenedSaysWhenYouLeft() {
        let left: PlaceStayTrack = PlaceStayRules.leaving(at: at(14, 5), track: PlaceStayTrack())
        XCTAssertEqual(text(track([fix(at(17, 5))], from: left), now: at(17, 5)), "Tu y es, arrivée après 14:05")
        XCTAssertEqual(text(left, now: at(17, 5)), "Tu y es, arrivée après 14:05")
        XCTAssertEqual(text(track([fix(at(17, 5))]), now: at(17, 5)), "Tu y es depuis au moins 17:05")
    }

    func testVisitFromTheSystemWinsUnlessYouMoved() {
        let arrival: PlaceArrival = PlaceArrival(latitude: 48.85, longitude: 2.35, accuracy: 30, date: at(14, 20))
        XCTAssertEqual(text(track([fix(at(14, 10), north: 3000), fix(at(14, 28))]), now: at(17, 5), arrival: arrival), "Tu y es depuis 14:20")
        let back: PlaceStayTrack = track([fix(at(14, 28)), fix(at(15, 40), north: 3000), fix(at(16, 2))])
        XCTAssertEqual(text(back, now: at(17, 5), arrival: arrival), "Tu y es depuis environ 16:02")
    }

    /// Plus d'un jour au même endroit : gardé si ta position le confirme.
    func testLongStayIsKeptWhenConfirmed() {
        let arrival: PlaceArrival = PlaceArrival(latitude: 48.85, longitude: 2.35, accuracy: 30, date: at(18, 20, day: 21))
        XCTAssertEqual(text(PlaceStayTrack(), now: at(17, 5), arrival: arrival), "Tu y es depuis samedi 21 novembre, 18:20")
        XCTAssertNil(PlaceHereRules.here(fix: nil, arrival: arrival, now: at(17, 5)))
    }

    func testDriftSpeedAndVagueFixes() {
        let calm: PlaceStayTrack = track([fix(at(14)), fix(at(14, 30), north: 60), fix(at(15), speed: 5), fix(at(15, 30), north: 900, accuracy: 1500)])
        XCTAssertEqual(calm.stay?.since, at(14))
        XCTAssertEqual(calm.stay?.lastSeen, at(15))
        let driving: PlaceStayTrack = track([fix(at(14)), fix(at(14, 30), north: 2000, speed: 12)])
        XCTAssertNil(driving.stay)
        XCTAssertEqual(driving.awayAt, at(14, 30))
        XCTAssertNil(track([fix(at(14)), fix(at(14, 30), north: 5000, accuracy: 1500)]).stay)
        // Plus ancienne que la dernière : ignorée.
        XCTAssertEqual(track([fix(at(14)), fix(at(13), north: 5000)]).stay?.since, at(14))
    }

    func testLeavingForgetsThePlaceButNotALaterOne() {
        let here: PlaceStayTrack = track([fix(at(14))])
        XCTAssertNil(PlaceStayRules.leaving(at: at(15), track: here).stay)
        XCTAssertEqual(PlaceStayRules.leaving(at: at(13), track: here), here)
    }

    func testSavesOnlyWhatMatters() {
        let old: PlaceStayTrack = track([fix(at(14))])
        XCTAssertFalse(PlaceStayRules.isWorthSaving(PlaceStayRules.adding(fix(at(14, 2)), to: old), over: old))
        XCTAssertTrue(PlaceStayRules.isWorthSaving(PlaceStayRules.adding(fix(at(14, 6)), to: old), over: old))
        XCTAssertTrue(PlaceStayRules.isWorthSaving(PlaceStayRules.adding(fix(at(14, 6), north: 4000), to: old), over: old))
    }
}
