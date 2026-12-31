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

    func testNotesOfferEachDayOnceWithItsPlaces() {
        var facts: AppFacts = AppFacts()
        let now: Date = makeDate(cal, 2026, 11, 17, 12, 0)
        func session(_ day: Int, _ hour: Int, _ place: String?, ended: Bool = true) -> SessionFact {
            return SessionFact(start: makeDate(cal, 2026, 11, day, hour, 0), end: ended ? makeDate(cal, 2026, 11, day, hour + 2, 0) : nil, placeName: place)
        }
        facts.sessions = [session(1, 9, "Fac"), session(16, 9, "Fac"), session(16, 13, "Fac"), session(16, 18, nil), session(17, 10, "Fac", ended: false)]
        let list: [Starter] = Starters.notes(facts: facts, now: now, calendar: cal)
        XCTAssertEqual(list.map { $0.detail }, ["Fac, Taf"])
        XCTAssertEqual(list.map { $0.title }, ["Lundi 16 novembre"])
        XCTAssertNil(list.first?.sourceID, "deux lieux : la note est celle du jour")
        facts.sessions = [session(15, 9, "Fac"), session(16, 9, "Fac"), session(16, 13, "Fac")]
        let single: [Starter] = Starters.notes(facts: facts, now: now, calendar: cal)
        XCTAssertEqual(single.map { $0.detail }, ["Fac", "Fac"])
        XCTAssertEqual(single.first?.sourceID, facts.sessions.last?.id)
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

    /// Lundi 16 novembre 2026 : arrivé à 8 h 10, parti à 12 h 03, c'est le cours de 8 h à 12 h.
    func testClassesAlreadyFollowedFillTheTimetable() {
        var facts: AppFacts = AppFacts()
        let now: Date = makeDate(cal, 2026, 11, 18, 12, 0)
        let place: UUID = UUID()
        func seen(_ day: Int, _ hour: Int, _ minute: Int, _ minutes: Int, _ activity: ActivityType = .education) -> SessionFact {
            let start: Date = makeDate(cal, 2026, 11, day, hour, minute)
            return SessionFact(activity: activity, start: start, end: start.addingTimeInterval(Double(minutes) * 60), placeID: place)
        }
        facts.sessions = [seen(1, 8, 0, 120), seen(9, 8, 5, 235), seen(16, 8, 10, 233), seen(17, 14, 0, 120, .work), seen(17, 15, 35, 120)]
        let found: [SchoolCourse] = Starters.classes(facts: facts, known: [], now: now, calendar: cal)
        XCTAssertEqual(found.map { $0.weekday }, [1, 2])
        XCTAssertEqual(found.map { $0.startMinutes }, [480, 930])
        XCTAssertEqual(found.map { $0.endMinutes }, [720, 1050])
        XCTAssertEqual(found.first?.placeUID, place)
        XCTAssertEqual(Starters.classes(facts: facts, known: [found[0]], now: now, calendar: cal).map { $0.weekday }, [2], "déjà dans l'emploi du temps")
    }
}
