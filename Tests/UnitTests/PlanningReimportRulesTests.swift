import XCTest
@testable import PersonalLifeTracker

/// Le planning refait par le responsable remplace l'ancien.
final class PlanningReimportRulesTests: XCTestCase {
    private var calendar: Calendar {
        var c: Calendar = TestCalendar.utc
        c.firstWeekday = 2
        return c
    }

    private func at(_ day: Int, _ hour: Int) -> Date { return nov16(hour, 0).addingTimeInterval(TimeInterval((day - 16) * 86_400)) }

    private func slot(_ day: Int, _ from: Int, _ to: Int, imported: Bool = true) -> KnownPlanSlot {
        return KnownPlanSlot(id: UUID(), start: at(day, from), end: at(day, to), isImported: imported)
    }

    private func new(_ day: Int, _ from: Int, _ to: Int) -> DateInterval { return DateInterval(start: at(day, from), end: at(day, to)) }

    func testSamePlanningChangesNothing() {
        let old: [KnownPlanSlot] = [slot(18, 9, 13), slot(20, 14, 18)]
        XCTAssertEqual(PlanningReimportRules.changes(existing: old, new: [new(18, 9, 13), new(20, 14, 18)], now: at(16, 8), calendar: calendar), [])
    }

    func testMovedHoursReplaceTheOldOnes() {
        let old: [KnownPlanSlot] = [slot(18, 9, 13), slot(20, 14, 18), slot(21, 8, 12)]
        let list: [PlanningReplacement] = PlanningReimportRules.changes(existing: old, new: [new(18, 10, 14), new(20, 19, 22)], now: at(16, 8), calendar: calendar)
        XCTAssertEqual(list.map { $0.old.id }, old.map { $0.id })
        XCTAssertEqual(list.map { $0.new }, [new(18, 10, 14), new(20, 19, 22), nil])
        XCTAssertEqual(list.map { $0.isRequired }, [true, false, false])
    }

    func testWhatYouTypedAndOtherWeeksStay() {
        let old: [KnownPlanSlot] = [slot(21, 8, 12, imported: false), slot(25, 8, 12), slot(16, 9, 12)]
        let list: [PlanningReplacement] = PlanningReimportRules.changes(existing: old, new: [new(18, 9, 13), new(20, 14, 18)], now: at(17, 8), calendar: calendar)
        XCTAssertEqual(list, [])
    }

    func testADaySaidOffRemovesItsShift() {
        let old: [KnownPlanSlot] = [slot(18, 9, 13), slot(20, 14, 18, imported: false), slot(21, 9, 12)]
        let list: [PlanningReplacement] = PlanningReimportRules.changes(existing: old, new: [], cancelled: [at(20, 0)], now: at(16, 8), calendar: calendar)
        XCTAssertEqual(list.map { $0.old.id }, [old[1].id])
        XCTAssertEqual(list.map { $0.new }, [nil])
        XCTAssertEqual(list.map { $0.isRequired }, [false])
    }

    func testASingleShiftSentByMessageRemovesNothingElse() {
        let list: [PlanningReplacement] = PlanningReimportRules.changes(existing: [slot(20, 14, 18)], new: [new(18, 9, 13)], now: at(16, 8), calendar: calendar)
        XCTAssertEqual(list, [])
    }
}
