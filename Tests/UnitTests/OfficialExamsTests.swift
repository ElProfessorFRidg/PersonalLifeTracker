import XCTest
@testable import PersonalLifeTracker

/// Les dates officielles de 2027 et le chemin jusqu'aux épreuves.
final class OfficialExamsTests: XCTestCase {
    private var paris: Calendar {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris")!
        return c
    }

    private func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        return paris.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testDatesAreTheOfficialOnes() throws {
        let general: OfficialExam = try XCTUnwrap(OfficialExams.all.first(where: { $0.id == "general" }))
        let period: ExamPeriod = try XCTUnwrap(OfficialExams.period(general, calendar: paris))
        XCTAssertEqual(period.exams.map { $0.start }, [day(2027, 6, 14, 8), day(2027, 6, 16, 8), day(2027, 6, 17, 8)])
        XCTAssertEqual(period.endDay, day(2027, 7, 2))
        let techno: OfficialExam = try XCTUnwrap(OfficialExams.all.first(where: { $0.id == "techno" }))
        XCTAssertEqual(techno.series.count, 7)
        XCTAssertTrue(techno.series.allSatisfy { $0.papers.first?.title == "Philosophie" })
        let brevet: OfficialExam = try XCTUnwrap(OfficialExams.all.first(where: { $0.id == "brevet" }))
        XCTAssertEqual(OfficialExams.period(brevet, calendar: paris)?.exams.last?.start, day(2027, 6, 28, 10))
        XCTAssertTrue(OfficialExams.isOfficial(period))
        XCTAssertFalse(OfficialExams.isOfficial(ExamPeriod(title: "Partiels", startDay: period.startDay, endDay: period.endDay)))
    }

    /// Aucun jour d'épreuve un dimanche, et tout est dans la période.
    func testEveryPaperIsAWeekdayInsideItsPeriod() {
        for exam in OfficialExams.all.flatMap({ [$0] + $0.series }) where !exam.papers.isEmpty {
            guard let period = OfficialExams.period(exam, calendar: paris) else { return XCTFail(exam.id) }
            for paper in period.exams {
                XCTAssertFalse([1, 7].contains(paris.component(.weekday, from: paper.start)), "\(exam.id) \(paper.title)")
                XCTAssertTrue(ExamModeRules.covers(period, day: paper.start, calendar: paris))
            }
        }
    }

    func testOfferedOnlyWhileUseful() {
        XCTAssertEqual(OfficialExams.upcoming(now: day(2026, 12, 25), calendar: paris).count, 6)
        XCTAssertFalse(OfficialExams.upcoming(now: day(2027, 6, 10), calendar: paris).contains(where: { $0.id == "cap" }))
        XCTAssertTrue(OfficialExams.upcoming(now: day(2027, 7, 20), calendar: paris).isEmpty)
        XCTAssertTrue(OfficialExams.upcoming(now: day(2026, 6, 1), calendar: paris).isEmpty)
    }

    func testPathHasOneSquarePerDay() {
        // Vendredi 25 décembre 2026 : quatre cases vides avant, du lundi au jeudi.
        let now: Date = day(2026, 12, 25, 10)
        let period: ExamPeriod = ExamPeriod(title: "Partiels", startDay: day(2027, 1, 4), endDay: day(2027, 1, 8),
                                            exams: [ExamEntry(title: "Droit", start: day(2027, 1, 5, 9))])
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: day(2026, 12, 26, 18), end: day(2026, 12, 26, 21))]
        let path: [ExamPathDay] = ExamPath.days(period, facts: facts, isBreak: { $0 < day(2027, 1, 4) }, now: now, calendar: paris)
        XCTAssertEqual(path.count, 4 + 12)
        XCTAssertEqual(Array(path.prefix(6)), [.none, .none, .none, .none, .holiday, .work])
        XCTAssertEqual(path.last, .exam)
        XCTAssertEqual(path[path.count - 2], .free)
        XCTAssertTrue(ExamPath.days(period, facts: facts, isBreak: { _ in false }, now: day(2027, 2, 1), calendar: paris).isEmpty)
    }
}
