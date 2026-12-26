import XCTest
@testable import PersonalLifeTracker

/// Les pourboires. 2026-11-16 est un lundi.
final class TipsTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc
    private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { return makeDate(cal, 2026, 11, d, h, m) }
    private func worked(_ d: Int, _ from: Int, _ to: Int) -> SessionFact { return SessionFact(activity: .work, start: at(d, from), end: at(d, to)) }

    private func facts(_ sessions: [SessionFact]) -> AppFacts {
        var facts: AppFacts = AppFacts()
        facts.sessions = sessions
        return facts
    }

    func testATipGoesToItsShift() {
        let evening: SessionFact = worked(16, 18, 23)
        let all: AppFacts = facts([worked(16, 9, 12), evening])
        XCTAssertEqual(Tips.session(for: at(16, 23, 30), facts: all, now: at(16, 23, 30), calendar: cal)?.id, evening.id)
        XCTAssertEqual(Tips.session(for: at(17, 9), facts: all, now: at(17, 9), calendar: cal)?.id, evening.id)
        XCTAssertNil(Tips.session(for: at(18, 9), facts: all, now: at(18, 9), calendar: cal))
        XCTAssertNil(Tips.session(for: at(15, 9), facts: all, now: at(15, 9), calendar: cal))
    }

    func testTheHourAndTheBestDay() {
        // Deux mardis à 1 €/h, deux samedis à 4 €/h, un vendredi seul qui ne compte pas dans la comparaison.
        let sessions: [SessionFact] = [worked(3, 18, 22), worked(10, 18, 22), worked(7, 18, 23), worked(14, 18, 23), worked(13, 18, 20)]
        let cents: [Int] = [400, 400, 2000, 2000, 5000]
        let tips: [Tip] = zip(sessions, cents).map { Tip(date: $0.end ?? $0.start, cents: $1, sessionID: $0.id) }
        let shifts: [Tips.Shift] = Tips.shifts(tips, facts: facts(sessions + [worked(1, 9, 12)]), now: at(20, 9))
        // Avant le premier pourboire noté, on ne sait pas : le 1er ne compte pas.
        XCTAssertEqual(shifts.count, 5)
        let days: [Int?] = Tips.byWeekday(shifts, calendar: cal)
        XCTAssertEqual(days[1], 100)
        XCTAssertEqual(days[5], 400)
        XCTAssertNil(days[4])
        XCTAssertEqual(Tips.bestDay(days), 5)
        XCTAssertNil(Tips.bestDay([nil, 100, nil, nil, nil, nil, nil]))
        XCTAssertNil(Tips.bestDay([nil, 100, nil, nil, nil, 100, nil]))
        XCTAssertEqual(Tips.perHour(shifts), 490)
        XCTAssertNil(Tips.perHour([]))
        XCTAssertEqual(Tips.total(tips, in: DateInterval(start: at(10, 0), end: at(14, 0))), 5400)
    }

    func testChangeAndNames() {
        XCTAssertEqual(Tips.change(3770), [2000, 1000, 500, 200, 50, 20])
        XCTAssertEqual(Tips.change(5), [])
        XCTAssertEqual(Tips.pieces.map { Tips.pieceText($0) }, ["20 c", "50 c", "1 €", "2 €", "5 €", "10 €", "20 €"])
        XCTAssertTrue(Tips.fits("Le Café des Arts"))
        XCTAssertTrue(Tips.fits("Bar-tabac du coin"))
        XCTAssertFalse(Tips.fits("Barbier Matériaux"))
    }

    func testThePileStaysInTheGlass() {
        let places: [Tips.Place] = Tips.pile(Array(repeating: 200, count: Tips.mostCoins) + [500, 1000, 2000])
        XCTAssertTrue(places.allSatisfy { abs($0.x) <= 0.9 })
        XCTAssertLessThan(places.prefix(Tips.mostCoins).map { $0.y }.max() ?? 0, 150)
        // Une pièce ne change pas de place quand la suivante tombe.
        XCTAssertEqual(Array(Tips.pile([100, 200, 50, 500]).prefix(3)), Tips.pile([100, 200, 50]))
    }

    func testAskedOnceAfterAShift() {
        let shift: SessionFact = worked(16, 18, 22)
        let old: TipsData = TipsData(tips: [Tip(date: at(10, 22), cents: 500)])
        XCTAssertEqual(Tips.nudge(old, facts: facts([shift]), now: at(16, 22, 30))?.title, "T'as eu des pourboires ?")
        XCTAssertNil(Tips.nudge(TipsData(), facts: facts([shift]), now: at(16, 22, 30)))
        XCTAssertNil(Tips.nudge(old, facts: facts([shift]), now: at(17, 9)))
        XCTAssertNil(Tips.nudge(TipsData(tips: [Tip(date: at(16, 22), cents: 500, sessionID: shift.id)]), facts: facts([shift]), now: at(16, 22, 30)))
    }
}
