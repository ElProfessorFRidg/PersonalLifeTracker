import XCTest
@testable import PersonalLifeTracker

/// Semaine du lundi 16 novembre 2026 (UTC), vue le mercredi 18 à 12:00. Attendus calculés à la main.
final class PlanningWeekLinesTests: XCTestCase {
    private let utc: Calendar = TestCalendar.utc
    private let shop: UUID = UUID()
    private var week: DateInterval { return DateInterval(start: nov16(0, 0), end: makeDate(utc, 2026, 11, 23, 0, 0)) }
    private var now: Date { return at(18, 12) }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        return makeDate(utc, 2026, 11, day, hour, minute)
    }

    private func work(_ day: Int, _ from: Int, _ to: Int) -> PlanningBusy {
        return PlanningBusy(shiftID: UUID(), start: at(day, from), end: at(day, to), activity: .work, placeID: shop, title: "Taf")
    }

    private func lesson(_ day: Int, _ from: Int, _ to: Int, _ title: String) -> PlanningBusy {
        return PlanningBusy(start: at(day, from), end: at(day, to), activity: .education, title: title)
    }

    private func days(_ busy: [PlanningBusy], _ sessions: [SessionFact] = [], visits: [PlaceVisitObservation] = [],
                      skipped: Set<String> = [], conflicts: Set<UUID> = []) -> [PlanningWeekDay] {
        return PlanningWeekLines.days(week: week, busy: busy, sessions: sessions, visits: { [shop] in $0 == shop ? visits : [] }, skipped: skipped,
                                      conflictIDs: conflicts, base: .exact, now: now, calendar: utc)
    }

    /// Lundi fait, mardi passé sans rien, jeudi à venir : sept jours, une ligne chacun.
    func testStatesOfTheWeek() {
        let slots: [PlanningBusy] = [work(16, 14, 18), work(17, 14, 18), work(19, 14, 18)]
        let done: SessionFact = SessionFact(start: at(16, 13, 52), end: at(16, 18, 7), source: .gps, placeID: shop)
        let list: [PlanningWeekDay] = days(slots, [done])
        XCTAssertEqual(list.count, 7)
        XCTAssertEqual(list.map { $0.lines.count }, [1, 1, 0, 1, 0, 0, 0])
        let monday: PlanningWeekLine = list[0].lines[0]
        XCTAssertEqual(monday.state, .done)
        XCTAssertEqual(monday.planned, DateInterval(start: at(16, 14), end: at(16, 18)))
        // 13:52 à 18:07 : 4 h 15, soit 15 min de plus.
        XCTAssertEqual(monday.minutes, 255)
        XCTAssertEqual(monday.gapMinutes, 15)
        XCTAssertTrue(monday.isDetected)
        XCTAssertNil(monday.seen)
        XCTAssertEqual(list[1].lines[0].state, .missed)
        XCTAssertTrue(list[1].lines[0].isWaiting)
        XCTAssertEqual(list[3].lines[0].state, .plain)
    }

    /// 8 h 05 à 11 h 58 comptées 8 h à 12 h : la durée n'est plus celle des heures écrites, la ligne le dit.
    func testRecountedHoursAreFlagged() {
        let rounded: SessionFact = SessionFact(start: at(16, 8, 5), end: at(16, 11, 58), chosenStart: at(16, 8), chosenEnd: at(16, 12), source: .gps, placeID: shop)
        func monday(_ base: CalculationBase) -> PlanningWeekLine? {
            return PlanningWeekLines.days(week: week, busy: [], sessions: [rounded], visits: { _ in [] }, skipped: [], conflictIDs: [],
                                          base: base, now: now, calendar: utc)[0].lines.first
        }
        XCTAssertEqual(monday(.fullHours)?.minutes, 240)
        XCTAssertEqual(monday(.fullHours)?.isRecounted, true)
        XCTAssertEqual(monday(.exact)?.minutes, 233)
        XCTAssertEqual(monday(.exact)?.isRecounted, false)
        // Créneau à venir et cours isolé : leur durée est celle de leurs heures.
        let plain: [PlanningWeekDay] = days([work(19, 14, 18), lesson(20, 8, 10, "Maths")])
        XCTAssertEqual(plain.flatMap { $0.lines }.map { $0.isRecounted }, [false, false])
        // Deux cours avec un trou : 3 h de cours entre 8 h et 14 h.
        let split: [PlanningWeekDay] = days([lesson(20, 8, 10, "Maths"), lesson(20, 13, 14, "Anglais")])
        XCTAssertEqual(split[4].lines.map { $0.minutes }, [180])
        XCTAssertEqual(split[4].lines.map { $0.isRecounted }, [true])
    }

    /// « Non » : la ligne reste, sans rien demander. Une session détectée attend ta réponse.
    func testSkippedAndToConfirm() {
        let slot: PlanningBusy = work(17, 14, 18)
        let key: String = PlannedWorkDismissals.id(shift: slot.shiftID!, start: slot.start, end: slot.end)
        let guessed: SessionFact = SessionFact(start: at(16, 9), end: at(16, 12), source: .gps, isConfirmed: false, placeID: shop)
        let list: [PlanningWeekDay] = days([slot], [guessed], skipped: [key])
        XCTAssertEqual(list[0].lines.map { $0.state }, [.toConfirm])
        XCTAssertEqual(list[1].lines.map { $0.state }, [.skipped])
        XCTAssertFalse(list[1].lines[0].isWaiting)
    }

    /// Rien de noté, mais la position t'a vu : arrivée et départ s'affichent. Une demi-heure sur place ne suffit pas.
    func testSeenHours() {
        let slot: PlanningBusy = work(17, 14, 18)
        let long: PlaceVisitObservation = PlaceVisitObservation(arrival: at(17, 13, 50), departure: at(17, 18, 10), accuracy: 20)
        XCTAssertEqual(days([slot], visits: [long])[1].lines[0].seen, DateInterval(start: at(17, 13, 50), end: at(17, 18, 10)))
        let short: PlaceVisitObservation = PlaceVisitObservation(arrival: at(17, 14), departure: at(17, 14, 30), accuracy: 20)
        XCTAssertNil(days([slot], visits: [short])[1].lines[0].seen)
        // Noté aux heures prévues : les vraies heures restent visibles à côté.
        let logged: SessionFact = SessionFact(start: at(17, 14), end: at(17, 18), source: .planning, placeID: shop)
        let line: PlanningWeekLine = days([slot], [logged], visits: [long])[1].lines[0]
        XCTAssertEqual(line.state, .done)
        XCTAssertEqual(line.gapMinutes, 0)
        XCTAssertEqual(line.seen?.start, at(17, 13, 50))
    }

    /// Quatre cours le jeudi : une ligne de 8:00 à 16:00, 6 h de cours sans le midi.
    func testClassesOfADayShareOneLine() {
        let list: [PlanningWeekDay] = days([lesson(19, 8, 10, "Maths"), lesson(19, 10, 11, "Anglais"), lesson(19, 13, 14, "Maths"), lesson(19, 14, 16, "Sport")]
            + [lesson(20, 8, 9, "Maths")])
        let thursday: PlanningWeekLine = list[3].lines[0]
        XCTAssertEqual(list[3].lines.count, 1)
        XCTAssertEqual(thursday.titles, ["Maths", "Anglais", "Sport"])
        XCTAssertEqual(thursday.start, at(19, 8))
        XCTAssertEqual(thursday.end, at(19, 16))
        XCTAssertEqual(thursday.minutes, 360)
        XCTAssertEqual(PlanningWeekLines.subjects(["Maths", "Anglais", "Sport", "SVT"]), "Maths, Anglais et 2 autres")
        XCTAssertEqual(list[4].lines.map { $0.titles }, [["Maths"]])
    }

    /// Session en cours : le créneau d'aujourd'hui n'est pas répété. Le conflit reste signalé sur son créneau.
    func testRunningAndConflict() {
        let today: PlanningBusy = work(18, 10, 14)
        let later: PlanningBusy = work(20, 10, 14)
        let running: SessionFact = SessionFact(start: at(18, 10, 5), end: nil, source: .gps, placeID: shop)
        let list: [PlanningWeekDay] = days([today, later], [running], conflicts: [later.shiftID!])
        XCTAssertEqual(list[2].lines.map { $0.state }, [.running])
        XCTAssertEqual(list[2].lines[0].planned?.end, at(18, 14))
        XCTAssertTrue(list[4].lines[0].isConflict)
    }

    /// Planning en photo, sans lieu : ton seul taf donne le nom et les heures vues.
    func testShiftWithoutPlaceUsesTheOnlyWorkplace() {
        let slot: PlanningBusy = PlanningBusy(shiftID: UUID(), start: at(17, 14), end: at(17, 18), activity: .work, title: "Taf")
        let visit: PlaceVisitObservation = PlaceVisitObservation(arrival: at(17, 13, 50), departure: at(17, 18, 10), accuracy: 20)
        func line(_ place: UUID?) -> PlanningWeekLine {
            return PlanningWeekLines.days(week: week, busy: [slot], sessions: [], visits: { [shop] in $0 == shop ? [visit] : [] }, skipped: [],
                                          conflictIDs: [], onlyWorkPlace: place, base: .exact, now: now, calendar: utc)[1].lines[0]
        }
        XCTAssertEqual(line(shop).placeID, shop)
        XCTAssertEqual(line(shop).seen?.start, at(17, 13, 50))
        XCTAssertNil(line(nil).seen)
    }

    /// Une nuit commencée dimanche se lit le lundi.
    func testNightFromTheWeekBefore() {
        let night: SessionFact = SessionFact(start: at(15, 22), end: at(16, 6), placeID: shop)
        XCTAssertEqual(days([], [night])[0].lines.map { $0.minutes }, [480])
    }
}
