import XCTest
@testable import PersonalLifeTracker

/// Le ticket de fin de service. Novembre 2026 en UTC, attendus calculés à la main.
final class ShiftTicketTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { return makeDate(cal, 2026, 11, day, hour, minute) }

    private func work(_ day: Int, _ from: Int, _ to: Int) -> SessionFact {
        return SessionFact(start: at(day, from), end: at(day, to), placeName: "Supérette")
    }

    private func ticket(_ session: SessionFact, others: [SessionFact] = [], next: Date? = nil) -> ShiftTicket? {
        var facts: AppFacts = AppFacts()
        facts.sessions = others + [session]
        return ShiftTicket(session: session, facts: facts, netCents: 2844, week: (done: 649, quota: 780), next: next, calendar: cal)
    }

    /// Lundi 16, 18:00 à 21:00 avec 10 min de pause : 2 h 50.
    func testLinesOfAnOrdinaryShift() {
        var session: SessionFact = work(16, 18, 21)
        session.unpaid = [BreakInterval(start: at(16, 19), end: at(16, 19, 10))]
        let shown: ShiftTicket? = ticket(session, others: [work(9, 9, 13), work(10, 9, 13)], next: at(17, 18))
        XCTAssertEqual(shown?.place, "Supérette")
        XCTAssertEqual(shown?.day, "Lundi 16 novembre")
        XCTAssertEqual(shown?.times, [ShiftTicket.Line(label: "Arrivée", value: "18:00"), ShiftTicket.Line(label: "Départ", value: "21:00"),
                                      ShiftTicket.Line(label: "Pause", value: "10 min")])
        XCTAssertEqual(shown?.worked, "2 h 50")
        XCTAssertEqual(shown?.week, "10 h 49 / 13 h")
        XCTAssertEqual(shown?.number, 3)
        XCTAssertEqual(shown?.goodbye, "À demain, 18:00")
        XCTAssertEqual(shown?.code, "BRAVO 2H50")
        XCTAssertNil(shown?.stamp)
    }

    func testGoodbyeSaysWhenYouComeBack() {
        XCTAssertEqual(ShiftTicket.goodbye(next: at(16, 18), after: at(16, 12), calendar: cal), "À tout à l'heure, 18:00")
        XCTAssertEqual(ShiftTicket.goodbye(next: at(20, 9), after: at(16, 21), calendar: cal), "À vendredi, 09:00")
        XCTAssertEqual(ShiftTicket.goodbye(next: at(28, 9), after: at(16, 21), calendar: cal), "Au 28 novembre, 09:00")
        XCTAssertEqual(ShiftTicket.goodbye(next: nil, after: at(16, 21), calendar: cal), "À bientôt")
    }

    func testStampKeepsTheRarestReason() {
        func stamp(_ day: Int, _ from: Int, _ to: Int, longest: Int = 600, number: Int = 7) -> String? {
            let start: Date = at(day, from)
            let end: Date = start.addingTimeInterval(Double(to - from) * 3600)
            return ShiftTicket.stamp(start: start, end: end, minutes: (to - from) * 60, longest: longest, number: number, calendar: cal)
        }
        XCTAssertEqual(stamp(16, 18, 21, number: 1), "Premier")
        XCTAssertEqual(stamp(11, 18, 21, number: 100), "100e", "le centième passe avant le 11 novembre")
        XCTAssertEqual(stamp(11, 18, 21), "Férié")
        XCTAssertEqual(stamp(15, 9, 20), "Record", "onze heures un dimanche : le record d'abord")
        XCTAssertEqual(stamp(15, 9, 12), "Dimanche")
        XCTAssertEqual(stamp(16, 20, 25), "Nuit")
        XCTAssertNil(stamp(16, 18, 21, longest: 60, number: 3), "un record au troisième taf ne veut rien dire")
    }

    /// Fini depuis moins de trois heures, confirmé, plus d'un quart d'heure, et rien en cours.
    func testOnlyAFreshShiftPrintsAlone() {
        func fresh(_ sessions: [SessionFact], _ now: Date) -> SessionFact? {
            var facts: AppFacts = AppFacts()
            facts.sessions = sessions
            return ShiftTicket.fresh(in: facts, now: now, calendar: cal)
        }
        let done: SessionFact = work(16, 18, 21)
        XCTAssertEqual(fresh([work(15, 9, 12), done], at(16, 21, 5))?.id, done.id)
        XCTAssertNil(fresh([done], at(17, 0, 1)), "trois heures après, c'est trop tard")
        XCTAssertNil(fresh([done, SessionFact(activity: .shopping, start: at(16, 21, 2), end: nil)], at(16, 21, 5)))
        var unsure: SessionFact = done
        unsure.isConfirmed = false
        XCTAssertNil(fresh([unsure], at(16, 21, 5)))
        XCTAssertNil(fresh([SessionFact(start: at(16, 21), end: at(16, 21, 5))], at(16, 21, 6)), "lancée par erreur")
    }

    /// Table relue par un vrai lecteur de codes-barres : dix signes, une étoile de chaque côté.
    func testBarcodeWidths() {
        let bars: [Double] = Code39.bars("A")
        XCTAssertEqual(bars, [1, 2, 1, 1, 2, 1, 2, 1, 1, 1, 2, 1, 1, 1, 1, 2, 1, 1, 2, 1, 1, 2, 1, 1, 2, 1, 2, 1, 1])
        XCTAssertEqual(Code39.bars("BRAVO 3H00").reduce(0, +), 155)
        XCTAssertEqual(Code39.bars("é"), Code39.bars(""), "un signe inconnu saute")
    }
}
