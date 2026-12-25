import XCTest
@testable import PersonalLifeTracker

/// Mercredi 18 novembre 2026, 12:00 (UTC). Attendus calculés à la main.
final class PlanningHabitsTests: XCTestCase {
    private let utc: Calendar = TestCalendar.utc
    private let shop: UUID = UUID()
    private var now: Date { return at(18, 12) }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        return makeDate(utc, 2026, 11, day, hour, minute)
    }

    private func work(_ day: Int, _ from: Int, _ to: Int) -> ShiftFact {
        return ShiftFact(start: at(day, from), end: at(day, to), activity: .work, placeID: shop)
    }

    /// Samedis 7 et 14 de 14 à 18 h, dimanche 8 de 8 à 13 h, mardis 3, 10, 17 de 17 à 21 h.
    private var past: [ShiftFact] {
        return [work(7, 14, 18), work(14, 14, 18), work(8, 8, 13), work(3, 17, 21), work(10, 17, 21), work(17, 17, 21)]
    }

    /// Mardi 17 à 21 h revient le plus. Le samedi n'a que ses heures à lui, le lundi n'en a pas.
    func testUsualAndOwnHours() {
        XCTAssertEqual(PlanningHabits.usual(shifts: past, now: now, calendar: utc)?.startMinutes, 17 * 60)
        XCTAssertNil(PlanningHabits.usual(shifts: [], now: now, calendar: utc))
        XCTAssertEqual(PlanningHabits.ownHours(for: at(21, 0), shifts: past, now: now, calendar: utc).map { $0.startMinutes }, [14 * 60])
        XCTAssertTrue(PlanningHabits.ownHours(for: at(23, 0), shifts: past, now: now, calendar: utc).isEmpty)
    }

    /// Pour un samedi, les heures du samedi passent devant celles du mardi, pourtant plus fréquentes.
    func testSameWeekdayComesFirst() {
        let list: [PlanningHabitHours] = PlanningHabits.hours(for: at(21, 0), shifts: past, now: now, calendar: utc)
        XCTAssertEqual(list.map { $0.startMinutes }, [14 * 60, 17 * 60, 8 * 60])
        XCTAssertEqual(list.map { $0.lengthMinutes }, [240, 240, 300])
        XCTAssertEqual(list.first?.placeID, shop)
    }

    func testLimitAndEmptyHistory() {
        XCTAssertEqual(PlanningHabits.hours(for: at(21, 0), shifts: past, now: now, limit: 1, calendar: utc).count, 1)
        XCTAssertEqual(PlanningHabits.hours(for: at(21, 0), shifts: [], now: now, calendar: utc), [])
    }

    /// Un cours, un créneau vide et un taf d'il y a cinq mois ne sont pas des habitudes de taf.
    func testOnlyRecentWorkCounts() {
        let lesson: ShiftFact = ShiftFact(start: at(16, 8), end: at(16, 10), activity: .education)
        let old: ShiftFact = ShiftFact(start: makeDate(utc, 2026, 6, 13, 9, 0), end: makeDate(utc, 2026, 6, 13, 12, 0), activity: .work)
        XCTAssertEqual(PlanningHabits.hours(for: at(21, 0), shifts: [lesson, old, work(9, 10, 10)], now: now, calendar: utc), [])
    }

    /// Samedi 21 et mardi 24 : deux fois au moins le même jour. Le dimanche n'a eu lieu qu'une fois.
    func testUpcomingNeedsTwoOccurrences() {
        let list: [ShiftFact] = PlanningHabits.upcoming(shifts: past, leaves: [], from: now, days: 7, now: now, calendar: utc)
        XCTAssertEqual(list.map { $0.start }, [at(21, 14), at(24, 17)])
        XCTAssertEqual(list.map { $0.end }, [at(21, 18), at(24, 21)])
        XCTAssertEqual(list.map { $0.placeID }, [shop, shop])
    }

    /// Samedi déjà rempli à d'autres heures, mardi en congé : plus rien à proposer.
    func testUpcomingSkipsPlannedDaysAndLeaves() {
        let leave: LeaveFact = LeaveFact(startDay: at(24, 0), endDay: at(24, 0), kind: "paid")
        let list: [ShiftFact] = PlanningHabits.upcoming(shifts: past + [work(21, 8, 12)], leaves: [leave], from: now, days: 7, now: now, calendar: utc)
        XCTAssertEqual(list, [])
    }

    /// Un cours aux mêmes heures : pas de proposition qui crée un conflit.
    func testUpcomingAvoidsClasses() {
        let lesson: ShiftFact = ShiftFact(start: at(24, 16), end: at(24, 18), activity: .education)
        let list: [ShiftFact] = PlanningHabits.upcoming(shifts: past + [lesson], leaves: [], from: now, days: 7, now: now, calendar: utc)
        XCTAssertEqual(list.map { $0.start }, [at(21, 14)])
    }

    /// Une nuit de 22 h à 6 h finit le lendemain.
    func testNightEndsNextDay() {
        let slot: DateInterval? = PlanningHabits.interval(PlanningHabitHours(startMinutes: 22 * 60, lengthMinutes: 480), on: at(20, 0), calendar: utc)
        XCTAssertEqual(slot, DateInterval(start: at(20, 22), end: at(21, 6)))
    }

    // MARK: Semaines A et B

    func testRhythm() {
        XCTAssertNil(PlanningHabits.rhythm([-1]).map { $0.length })
        XCTAssertEqual(PlanningHabits.rhythm([-3, -2, -1]).map { $0.length }, 1)
        // Une semaine manquée sur six : toujours toutes les semaines.
        XCTAssertEqual(PlanningHabits.rhythm([-6, -5, -4, -2, -1]).map { $0.length }, 1)
        XCTAssertEqual(PlanningHabits.rhythm([-5, -3, -1]).map { $0.length }, 2)
        XCTAssertEqual(PlanningHabits.rhythm([-7, -4, -1]).map { $0.length }, 3)
        // A B B A : quatre semaines, dont la première et la dernière.
        XCTAssertEqual(PlanningHabits.rhythm([-8, -5, -4, -1]).map { $0.length }, 4)
        XCTAssertEqual(PlanningHabits.rhythm([-8, -5, -4, -1]).map { $0.slots }, [0, 3])
        // Deux fois en cinq semaines, sans régularité.
        XCTAssertNil(PlanningHabits.rhythm([-6, -1]).map { $0.length })
    }

    /// Semaines A (24 octobre et 7 novembre) : samedi 14 à 18 h. Semaines B (31 octobre, 14 novembre) : samedi 8 à 13 h.
    private var alternating: [ShiftFact] {
        let october: ShiftFact = ShiftFact(start: makeDate(utc, 2026, 10, 24, 14, 0), end: makeDate(utc, 2026, 10, 24, 18, 0), activity: .work)
        let halloween: ShiftFact = ShiftFact(start: makeDate(utc, 2026, 10, 31, 8, 0), end: makeDate(utc, 2026, 10, 31, 13, 0), activity: .work)
        return [october, halloween, work(7, 14, 18), work(14, 8, 13)]
    }

    /// Le 21 est une semaine A, le 28 une semaine B : chacun a son horaire.
    func testAlternatingWeeksGetTheirOwnHours() {
        XCTAssertEqual(PlanningHabits.hours(for: at(21, 0), shifts: alternating, now: now, calendar: utc).first?.startMinutes, 14 * 60)
        XCTAssertEqual(PlanningHabits.hours(for: at(28, 0), shifts: alternating, now: now, calendar: utc).first?.startMinutes, 8 * 60)
        let list: [ShiftFact] = PlanningHabits.upcoming(shifts: alternating, leaves: [], from: now, days: 12, now: now, calendar: utc)
        XCTAssertEqual(list.map { $0.start }, [at(21, 14), at(28, 8)])
    }

    /// Un horaire arrêté depuis six semaines n'est plus proposé tout seul.
    func testOldRhythmIsNotUpcoming() {
        let old: [ShiftFact] = [19, 26].map { ShiftFact(start: makeDate(utc, 2026, 9, $0, 14, 0), end: makeDate(utc, 2026, 9, $0, 18, 0), activity: .work) }
        XCTAssertEqual(PlanningHabits.upcoming(shifts: old, leaves: [], from: now, days: 7, now: now, calendar: utc), [])
        XCTAssertEqual(PlanningHabits.hours(for: at(21, 0), shifts: old, now: now, calendar: utc).first?.startMinutes, 14 * 60)
    }
}
