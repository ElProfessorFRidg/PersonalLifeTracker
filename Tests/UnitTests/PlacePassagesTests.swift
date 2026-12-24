import XCTest
@testable import PersonalLifeTracker

/// Dernier passage dans un lieu et sa phrase, dans la liste des lieux et sur la fiche.
final class PlacePassagesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc
    private let now: Date = nov17(16, 27)

    private func visit(_ start: Date, _ end: Date) -> PlaceVisitObservation {
        return PlaceVisitObservation(arrival: start, departure: end, accuracy: 20)
    }

    private func text(_ passage: PlacePassage?, isHere: Bool = false) -> String {
        return PlacePassages.text(passage, isHere: isHere, now: now, calendar: cal)
    }

    // MARK: Dernier passage

    func testNothingKnownGivesNoPassage() {
        XCTAssertNil(PlacePassages.last(visits: [], now: now))
        XCTAssertNil(PlacePassages.last(visits: [], exits: [nov17(9, 0)], now: now))
    }

    func testLatestFinishedVisitWinsAndTheFutureIsIgnored() {
        let visits: [PlaceVisitObservation] = [visit(nov16(14, 28), nov16(18, 3)), visit(nov16(8, 0), nov16(9, 0)), visit(nov17(18, 0), nov17(21, 0))]
        XCTAssertEqual(PlacePassages.last(visits: visits, now: now), PlacePassage(start: nov16(14, 28), end: nov16(18, 3)))
    }

    /// Le domicile n'a jamais de session : son journal suffit.
    func testHomeIsKnownFromItsZoneJournal() {
        let open: PlacePassage? = PlacePassages.last(visits: [], noted: [nov16(18, 20)], entries: [nov16(18, 20)], now: now)
        XCTAssertEqual(open, PlacePassage(start: nov16(18, 20), end: nil))
        let left: PlacePassage? = PlacePassages.last(visits: [], noted: [nov16(18, 20)], entries: [nov16(18, 20)], exits: [nov16(12, 0), nov17(7, 40)], now: now)
        XCTAssertEqual(left, PlacePassage(start: nov16(18, 20), end: nov17(7, 40)))
    }

    /// La même arrivée, vue par la zone et par la visite d'iOS, ne fait qu'un passage.
    func testSamePassageSeenTwiceIsJoined() {
        let night: PlaceVisitObservation = visit(nov16(18, 5), nov17(7, 45))
        XCTAssertEqual(PlacePassages.last(visits: [night], noted: [nov16(18, 20)], exits: [nov17(7, 40)], now: now), PlacePassage(start: nov16(18, 5), end: nov17(7, 45)))
        XCTAssertEqual(PlacePassages.last(visits: [night], noted: [nov16(18, 20)], now: now), PlacePassage(start: nov16(18, 5), end: nov17(7, 45)))
        // Revenu depuis : le passage en cours est le nouveau.
        XCTAssertEqual(PlacePassages.last(visits: [night], noted: [nov16(18, 20), nov17(12, 10)], exits: [nov17(7, 40)], now: now),
                       PlacePassage(start: nov17(12, 10), end: nil))
    }

    /// Une vieille arrivée dont la sortie a été ratée ne cache pas une visite plus récente.
    func testOldOpenArrivalDoesNotHideANewerVisit() {
        let old: Date = makeDate(cal, 2026, 11, 12, 18, 0)
        XCTAssertEqual(PlacePassages.last(visits: [visit(nov17(8, 0), nov17(9, 0))], noted: [old], now: now), PlacePassage(start: nov17(8, 0), end: nov17(9, 0)))
    }

    // MARK: Phrase

    func testTextSaysDayAndHours() {
        XCTAssertEqual(text(nil), "Pas encore de passage")
        XCTAssertEqual(text(PlacePassage(start: nov17(8, 57), end: nov17(12, 3))), "Aujourd'hui, 08:57\u{00A0}à\u{00A0}12:03")
        XCTAssertEqual(text(PlacePassage(start: nov16(14, 28), end: nov16(18, 3))), "Hier, 14:28\u{00A0}à\u{00A0}18:03")
        XCTAssertEqual(text(PlacePassage(start: nov16(18, 20), end: nil)), "Hier, arrivée\u{00A0}à\u{00A0}18:20")
    }

    /// Un dimanche passé porte sa date : « Dimanche » tout seul se lirait comme le prochain.
    func testOlderDaysCarryTheirDate() {
        let sunday: Date = makeDate(cal, 2026, 11, 15, 8, 0)
        XCTAssertEqual(text(PlacePassage(start: sunday, end: makeDate(cal, 2026, 11, 15, 13, 0))), "Dim. 15, 08:00\u{00A0}à\u{00A0}13:00")
        let old: Date = makeDate(cal, 2026, 10, 5, 8, 0)
        XCTAssertEqual(PlacePassages.day(old, now: now, calendar: cal), "Lun. 5 oct.")
    }

    func testTextWhenYouAreThere() {
        XCTAssertEqual(text(PlacePassage(start: nov17(14, 28), end: nil), isHere: true), "Tu y es depuis 14:28")
        XCTAssertEqual(text(PlacePassage(start: nov16(18, 20), end: nil), isHere: true), "Tu y es depuis hier, 18:20")
        // Départ déjà vu, ou arrivée trop vieille : l'heure ne veut plus rien dire.
        XCTAssertEqual(text(PlacePassage(start: nov17(8, 0), end: nov17(9, 0)), isHere: true), "Tu y es")
        XCTAssertEqual(text(PlacePassage(start: makeDate(cal, 2026, 11, 14, 18, 0), end: nil), isHere: true), "Tu y es")
        XCTAssertEqual(text(nil, isHere: true), "Tu y es")
    }
}
