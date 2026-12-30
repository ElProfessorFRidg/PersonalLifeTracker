import XCTest
@testable import PersonalLifeTracker

final class BilansModulesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func day(_ d: Int, _ h: Int, _ m: Int = 0, month: Int = 11) -> Date {
        return makeDate(TestCalendar.utc, 2026, month, d, h, m)
    }

    private func work(_ start: Date, _ end: Date) -> SessionFact {
        return SessionFact(start: start, end: end, placeName: "Magasin")
    }

    private func facts(_ sessions: [SessionFact]) -> AppFacts {
        var f = AppFacts()
        f.base = .exact
        f.sessions = sessions
        return f
    }

    func testRecap() {
        let f = facts([work(day(16, 9), day(16, 12)), work(day(17, 8), day(17, 14))])
        let r = BilansStats.recap(facts: f, in: FactPeriods.month(day(16, 0), calendar: cal), now: day(20, 0), calendar: cal)
        XCTAssertEqual(r.workMinutes, 540)
        XCTAssertEqual(r.streak, 2)
        XCTAssertEqual(r.longestDayMinutes, 360)
        XCTAssertEqual(r.earliestArrival, 480)
        XCTAssertEqual(r.topPlace, "Magasin")
    }

    func testRegularityNeedsFivePlannedSessions() {
        var f = facts([])
        for d in 16...19 {
            f.sessions.append(work(day(d, 8, 57), day(d, 12)))
            f.shifts.append(ShiftFact(start: day(d, 9), end: day(d, 12)))
        }
        let four = BilansStats.regularity(facts: f, activity: .work, weeks: 4, now: day(25, 0), calendar: cal)
        XCTAssertNil(four.medianArrivalDelta)
        f.sessions.append(work(day(20, 8, 57), day(20, 12)))
        f.shifts.append(ShiftFact(start: day(20, 9), end: day(20, 12)))
        let five = BilansStats.regularity(facts: f, activity: .work, weeks: 4, now: day(25, 0), calendar: cal)
        XCTAssertEqual(five.medianArrivalDelta, -3)
        XCTAssertEqual(five.meanDurationMinutes, 183)
        XCTAssertEqual(five.arrivalDeltas, [-3, -3, -3, -3, -3])
    }

    /// « 4 sur 5 » pour le taf : le bouton n'annonce pas les cours ni les courses en attente.
    func testPendingFollowsTheShownActivity() {
        var shift = work(day(16, 14), day(16, 18))
        shift.isConfirmed = false
        var lesson = shift, shopping = shift, unknown = shift, running = shift
        lesson.activity = .education
        shopping.activity = .shopping
        unknown.activity = .unknown
        running.end = nil
        let f = facts([work(day(15, 9), day(15, 12)), shift, lesson, shopping, unknown, running])
        XCTAssertEqual(BilansStats.pending(facts: f, activity: nil).count, 4)
        XCTAssertEqual(BilansStats.pending(facts: f, activity: .work).map { $0.activity }, [.work, .unknown])
        XCTAssertEqual(BilansStats.pending(facts: f, activity: .education).map { $0.activity }, [.education, .unknown])
    }

    func testHeatLevels() {
        XCTAssertEqual(BilansStats.level(minutes: 0), 0)
        XCTAssertEqual(BilansStats.level(minutes: 179), 1)
        XCTAssertEqual(BilansStats.level(minutes: 180), 2)
        XCTAssertEqual(BilansStats.level(minutes: 480), 4)
    }

    /// Des semaines entières : 4 h chaque samedi avant, 6 h depuis. La semaine en cours, une semaine vide et une en congé ne comptent pas.
    func testComparisonUsesWholeWeeks() {
        // Lundi 30 novembre. Samedis des 4 dernières semaines : 7, 14, 21, 28 novembre. Avant : 10, 17, 24, 31 octobre.
        var f = facts([10, 17, 24, 31].map { work(day($0, 9, month: 10), day($0, 13, month: 10)) } + [7, 14, 28].map { work(day($0, 9), day($0, 15)) })
        let now: Date = day(30, 20)
        f.sessions.append(work(day(30, 8), day(30, 9)))
        let c = BilansStats.weekComparison(facts: f, activity: .work, now: now, calendar: cal)
        XCTAssertEqual(c, BLComparison(current: 360, average: 240, periods: 4, percent: 50, topWeekday: 6,
                                       recentDays: [0, 0, 0, 0, 0, 360, 0], earlierDays: [0, 0, 0, 0, 0, 240, 0]))
        f.leaves = [LeaveFact(startDay: day(20, 0, month: 10), endDay: day(20, 0, month: 10))]
        XCTAssertNil(BilansStats.weekComparison(facts: f, activity: .work, now: now, calendar: cal))
    }

    /// Dès deux semaines, une première comparaison.
    func testTwoWeeksAreEnoughToStart() {
        var f = facts([work(day(14, 9), day(14, 13)), work(day(28, 9), day(28, 15))])
        let c = BilansStats.lastTwoWeeks(facts: f, activity: .work, now: day(30, 20), calendar: cal)
        XCTAssertEqual(c?.current, 360)
        XCTAssertEqual(c?.average, 240)
        XCTAssertEqual(c?.percent, 50)
        f.sessions.removeFirst()
        XCTAssertNil(BilansStats.lastTwoWeeks(facts: f, activity: .work, now: day(30, 20), calendar: cal))
    }

    func testNextBlock() {
        // Lundi 16 novembre : le prochain week-end est les 21 et 22.
        let block = BilansStats.nextBlock(selected: [6, 7], from: day(16, 10), calendar: cal)
        XCTAssertEqual(block, [day(21, 0), day(22, 0)])
        XCTAssertEqual(BilansStats.nextBlock(selected: [], from: day(16, 10), calendar: cal), [])
        XCTAssertEqual(BilansStats.nextRestDay(raw: "67", now: day(16, 10), calendar: cal), block.first)
        XCTAssertEqual(BilansStats.nextRestDay(raw: "", now: day(16, 10), calendar: cal), cal.startOfDay(for: day(16, 10)))
    }

    func testBalanceCountsOnlyFinishedDays() {
        let f = facts([work(day(16, 9), day(16, 15))])
        XCTAssertEqual(BilansStats.sleepMinutes(fromHour: 23, toHour: 7), 480)
        let list = BilansStats.balance(facts: f, week: FactPeriods.week(day(17, 0), calendar: cal), sleep: 480,
                                       now: day(17, 10), calendar: cal)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list.first?.free, 600)
    }

    func testAbsenceFromGap() {
        let f = facts([work(day(2, 9), day(2, 12)), work(day(16, 9), day(16, 12))])
        let a = BilansStats.absence(facts: f, minimumDays: 7, now: day(17, 9), calendar: cal)
        XCTAssertEqual(a?.start, day(3, 0))
        XCTAssertEqual(a?.end, day(16, 0))
        XCTAssertNil(BilansStats.absence(facts: f, minimumDays: 14, now: day(17, 9), calendar: cal))
    }

    func testHolidays2027() {
        // Pâques 2027 : 28 mars, donc lundi de Pâques le 29 mars et Ascension le 6 mai (un jeudi).
        let all = BilansStats.holidays(year: 2027, calendar: cal)
        XCTAssertEqual(all.count, 11)
        XCTAssertEqual(all.first(where: { $0.name == "Lundi de Pâques" })?.date, makeDate(cal, 2027, 3, 29, 0, 0))
        let ascension = makeDate(cal, 2027, 5, 6, 0, 0)
        XCTAssertEqual(BilansStats.bridge(for: ascension, calendar: cal), makeDate(cal, 2027, 5, 7, 0, 0))
    }

    func testSearchAccentsTyposAndAllWords() {
        XCTAssertTrue(BilansSearch.matches(query: "fevrier", text: "lundi 1 février"))
        XCTAssertTrue(BilansSearch.matches(query: "samdi courses", text: "Courses, samedi 21 novembre"))
        XCTAssertFalse(BilansSearch.matches(query: "samedi taf", text: "Courses, samedi 21 novembre"))
        XCTAssertFalse(BilansSearch.matches(query: "", text: "Courses"))
    }

    func testLiveMemosRespectExpiryAndArchive() {
        let place = UUID()
        let memos = [BLMemo(placeID: place, text: "a", expiry: day(16, 0)),
                     BLMemo(placeID: place, text: "b", expiry: day(15, 0)),
                     BLMemo(placeID: place, text: "c", archived: true)]
        XCTAssertEqual(BilansMemos.open(memos, now: day(16, 18), calendar: cal).map { $0.text }, ["a"])
        XCTAssertEqual(BilansMemos.live(memos, placeID: place, now: day(16, 18), calendar: cal).map { $0.text }, ["a"])
    }
}
