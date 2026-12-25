import XCTest
@testable import PersonalLifeTracker

/// Horaires proposés pour une session passée.
final class PastSlotsTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc
    private let shop: UUID = UUID()
    private let school: UUID = UUID()

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { return makeDate(cal, 2026, 11, day, hour, minute) }

    private func seen(_ day: Int, _ from: (Int, Int), _ to: (Int, Int), _ activity: ActivityType = .work, at place: UUID? = nil) -> PastSlots.Seen {
        return PastSlots.Seen(start: at(day, from.0, from.1), end: at(day, to.0, to.1), activity: activity, placeID: place ?? shop)
    }

    private func propose(_ day: Int, planned: [ShiftFact] = [], sessions: [PastSlots.Seen] = [], others: [SessionInterval] = [], now: Date) -> [SessionInterval] {
        return PastSlots.propose(day: at(day, 0), activity: .work, placeID: shop, planned: planned, sessions: sessions, others: others, now: now, calendar: cal)
    }

    /// 17:58 à 21:03 et 18:01 à 20:58 sont le même horaire. Le même jour de la semaine passe devant.
    func testHabitsAreRoundedAndTheSameWeekdayComesFirst() {
        let past: [PastSlots.Seen] = [seen(9, (17, 58), (21, 3)), seen(2, (18, 1), (20, 58)), seen(12, (8, 2), (12, 0)), seen(11, (8, 0), (12, 0)), seen(10, (8, 0), (12, 1))]
        // Le 16 est un lundi, comme le 9 et le 2.
        XCTAssertEqual(propose(16, sessions: past, now: at(17, 9)), [SessionInterval(start: at(16, 18), end: at(16, 21)), SessionInterval(start: at(16, 8), end: at(16, 12))])
    }

    func testThePlanningComesFirstWithoutRepeating() {
        let shift: ShiftFact = ShiftFact(start: at(16, 18), end: at(16, 21), activity: .work)
        let slots: [SessionInterval] = propose(16, planned: [shift], sessions: [seen(9, (8, 0), (12, 0)), seen(10, (18, 0), (21, 0))], now: at(17, 9))
        XCTAssertEqual(slots.map { $0.start }, [at(16, 18), at(16, 8)])
    }

    /// Ni par-dessus une session notée, ni dans le futur, ni à un autre lieu, ni pour une autre activité.
    func testImpossibleSlotsStayOut() {
        let past: [PastSlots.Seen] = [seen(9, (8, 0), (12, 0)), seen(9, (18, 0), (21, 0)), seen(9, (13, 0), (15, 0), .work, at: school), seen(9, (13, 0), (16, 0), .education)]
        let noted: SessionInterval = SessionInterval(start: at(16, 11), end: at(16, 12, 30))
        XCTAssertTrue(propose(16, sessions: past, others: [noted], now: at(16, 20)).isEmpty)
        XCTAssertEqual(propose(16, sessions: past, others: [noted], now: at(16, 21)).map { $0.start }, [at(16, 18)])
    }

    func testANightShiftEndsTheNextDay() {
        let night: PastSlots.Seen = PastSlots.Seen(start: at(9, 22), end: at(10, 6), activity: .work, placeID: shop)
        XCTAssertEqual(propose(16, sessions: [night], now: at(17, 9)), [SessionInterval(start: at(16, 22), end: at(17, 6))])
    }

    /// Mardi à 4 h du matin : la dernière saisie oubliée est celle de lundi, pas la dernière heure.
    func testTheLastForgottenHabitIsFoundInPastDays() {
        let mondays: [PastSlots.Seen] = [seen(9, (18, 0), (21, 0)), seen(2, (18, 0), (21, 0)), seen(12, (8, 0), (12, 0))]
        func latest(_ sessions: [PastSlots.Seen], leave: [DateInterval] = []) -> SessionInterval? {
            return PastSlots.latest(activity: .work, placeID: shop, sessions: sessions, leaveDays: leave, others: [], now: at(17, 4), calendar: cal)
        }
        XCTAssertEqual(latest(mondays), SessionInterval(start: at(16, 18), end: at(16, 21)))
        XCTAssertNil(latest(mondays + [seen(16, (17, 0), (18, 0))]), "lundi déjà noté, jeudi vu une seule fois")
        XCTAssertNil(latest(mondays, leave: [DateInterval(start: at(16, 0), end: at(17, 0))]))
    }
}
