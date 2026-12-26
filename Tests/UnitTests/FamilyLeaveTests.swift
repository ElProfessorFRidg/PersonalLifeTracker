import XCTest
@testable import PersonalLifeTracker

final class FamilyLeaveTests: XCTestCase {

    private let cal: Calendar = TestCalendar.paris

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { return makeDate(cal, y, m, d, 0, 0) }

    /// Jours ouvrables : le dimanche et les fériés ne comptent pas, le samedi si.
    func testTheLastDaySkipsSundaysAndHolidays() {
        XCTAssertEqual(FamilyEvent.death.lastDay(from: day(2026, 12, 7), calendar: cal), day(2026, 12, 9))
        XCTAssertEqual(FamilyEvent.death.lastDay(from: day(2026, 12, 11), calendar: cal), day(2026, 12, 14))
        XCTAssertEqual(FamilyEvent.death.lastDay(from: day(2026, 12, 24), calendar: cal), day(2026, 12, 28))
        XCTAssertEqual(FamilyEvent.mobilisation.lastDay(from: day(2026, 12, 8), calendar: cal), day(2026, 12, 8))
        XCTAssertEqual(FamilyEvent.childDeath.lastDay(from: day(2026, 11, 16), calendar: cal), day(2026, 11, 28))
        XCTAssertEqual(FamilyEvent.grandparent.lastDay(from: day(2026, 12, 8), calendar: cal), day(2026, 12, 8))
    }

    /// Payé, sans toucher au solde, et jamais pris pour des vacances.
    func testItIsPaidAndNotAHoliday() {
        let kind: LeaveKindChoice = .family
        XCTAssertTrue(kind.isPaid)
        XCTAssertFalse(kind.consumesBalance)
        XCTAssertFalse(kind.isVacation)
        XCTAssertFalse(LeaveKindChoice.holiday.isVacation)
        XCTAssertTrue(kind.isDelicate)
        XCTAssertFalse(LeaveKindChoice.paid.isDelicate)
        XCTAssertTrue(LeaveKindChoice.paid.isVacation)
        XCTAssertFalse(LeaveKindChoice.unpaid.isPaid)
        XCTAssertFalse(LeaveKindChoice.sick.isPaid)
    }

    func testTheNoteBringsTheEventBack() {
        for one in FamilyEvent.allCases { XCTAssertEqual(FamilyEvent.noted(one.title), one) }
        XCTAssertNil(FamilyEvent.noted("Week-end à Lyon"))
        XCTAssertEqual(Set(FamilyEvent.allCases.map { $0.title }).count, FamilyEvent.allCases.count)
    }

    func testTheMessageIsReady() {
        let from: Date = day(2026, 12, 7)
        let to: Date = day(2026, 12, 9)
        XCTAssertEqual(FamilyEvent.death.message(from: from, to: to, formal: true, name: "Sam", calendar: cal),
                       "Bonjour,\n\nJ'ai perdu un proche. Je serai en absence autorisée du lundi 7 décembre au mercredi 9 décembre. Je vous transmets le justificatif.\n\nBonne journée,\nSam")
        XCTAssertTrue(FamilyEvent.mobilisation.message(from: from, to: from, formal: false, name: "Sam", calendar: cal).contains("pas là le lundi 7 décembre. Je t'envoie ma convocation."))
    }

    /// Un deuil ne reçoit jamais « profite ».
    func testTheHomeStaysQuiet() {
        let now: Date = makeDate(cal, 2026, 12, 8, 10, 0)
        let leave: LeaveFact = LeaveFact(startDay: day(2026, 12, 7), endDay: day(2026, 12, 9), kind: "family")
        XCTAssertEqual(AccueilMots.moment(MotsInput(now: now, calendar: cal, leave: leave)), .away)
    }
}
