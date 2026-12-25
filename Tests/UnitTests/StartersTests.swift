import XCTest
@testable import PersonalLifeTracker

final class StartersTests: XCTestCase {
    private var cal: Calendar {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        c.firstWeekday = 2
        return c
    }

    func testSwapsOfferTheNextWorkShiftsOnly() {
        var facts: AppFacts = AppFacts()
        let now: Date = makeDate(cal, 2026, 11, 17, 12, 0)
        facts.shifts = [
            ShiftFact(start: makeDate(cal, 2026, 11, 20, 17, 0), end: makeDate(cal, 2026, 11, 20, 21, 0)),
            ShiftFact(start: makeDate(cal, 2026, 11, 18, 17, 0), end: makeDate(cal, 2026, 11, 18, 21, 0)),
            ShiftFact(start: makeDate(cal, 2026, 11, 18, 8, 0), end: makeDate(cal, 2026, 11, 18, 10, 0), activity: .education),
            ShiftFact(start: makeDate(cal, 2026, 11, 16, 17, 0), end: makeDate(cal, 2026, 11, 16, 21, 0)),
            ShiftFact(start: makeDate(cal, 2026, 12, 20, 17, 0), end: makeDate(cal, 2026, 12, 20, 21, 0))
        ]
        let list: [Starter] = Starters.swaps(facts: facts, now: now, calendar: cal)
        XCTAssertEqual(list.map { $0.title }, ["Mercredi 18 novembre", "Vendredi 20 novembre"])
        XCTAssertEqual(list.first?.detail, "17:00 à 21:00")
    }

    func testNotesOfferTheLastFinishedSessionsOncePerDayAndPlace() {
        var facts: AppFacts = AppFacts()
        let now: Date = makeDate(cal, 2026, 11, 17, 12, 0)
        func session(_ day: Int, _ hour: Int, _ place: String?, ended: Bool = true) -> SessionFact {
            return SessionFact(start: makeDate(cal, 2026, 11, day, hour, 0), end: ended ? makeDate(cal, 2026, 11, day, hour + 2, 0) : nil, placeName: place)
        }
        facts.sessions = [session(1, 9, "Fac"), session(16, 9, "Fac"), session(16, 13, "Fac"), session(16, 18, nil), session(17, 10, "Fac", ended: false)]
        let list: [Starter] = Starters.notes(facts: facts, now: now, calendar: cal)
        XCTAssertEqual(list.map { $0.detail }, ["Taf", "Fac"])
        XCTAssertEqual(list.map { $0.title }, ["Lundi 16 novembre", "Lundi 16 novembre"])
    }

    func testBlocksOfferTheNextWeekendAndTheHolidays() {
        let list: [Starter] = Starters.blocks(now: makeDate(cal, 2026, 12, 22, 12, 0), calendar: cal)
        XCTAssertEqual(list.count, 3)
        XCTAssertEqual(list.first?.title, "Le réveillon de Noël")
        XCTAssertEqual(list.last?.title, "Le week-end")
        XCTAssertEqual(list.last?.start, makeDate(cal, 2026, 12, 26, 0, 0))
        XCTAssertEqual(list.last?.end, makeDate(cal, 2026, 12, 27, 0, 0))
        // Un dimanche : le week-end proposé est celui d'après.
        let sunday: [Starter] = Starters.blocks(now: makeDate(cal, 2026, 11, 22, 12, 0), calendar: cal)
        XCTAssertEqual(sunday.first?.start, makeDate(cal, 2026, 11, 28, 0, 0))
    }
}
