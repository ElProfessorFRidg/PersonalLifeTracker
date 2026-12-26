import XCTest
@testable import PersonalLifeTracker

final class MeetUpTests: XCTestCase {
    private let paris: Calendar = TestCalendar.make("Europe/Paris")
    private func dec(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { return makeDate(paris, 2026, 12, d, h, m) }
    private func span(_ d: Int, _ h: Int, _ d2: Int, _ h2: Int, _ m2: Int = 0) -> DateInterval { return DateInterval(start: dec(d, h), end: dec(d2, h2, m2)) }

    private func code(_ name: String, _ busy: [DateInterval], unknown: Set<Int> = [], now: Date? = nil) -> MeetCode {
        return MeetCode.make(name: name, busy: busy, now: now ?? dec(14, 7), calendar: paris) { !unknown.contains(self.paris.component(.day, from: $0)) }
    }

    func testCodeSurvivesTheTrip() throws {
        let mine: MeetCode = code("léa", [span(14, 9, 14, 17, 10), span(18, 20, 19, 2)], unknown: [20, 21])
        XCTAssertEqual(mine.name, "Léa")
        XCTAssertLessThan(mine.link.count, 140)
        let read: MeetCode = try XCTUnwrap(MeetCode.find(in: MeetUp.invitation(mine, now: dec(14, 7), calendar: paris)))
        XCTAssertEqual(read, mine)
        XCTAssertNil(read.mask(on: read.firstDay + 6))
        // 17:10 : la demi-heure entamée est prise. 2 h du matin ne prend rien le lendemain.
        XCTAssertEqual(read.mask(on: read.firstDay), (2..<19).reduce(UInt32(0)) { $0 | 1 << UInt32($1) })
        XCTAssertEqual(read.mask(on: read.firstDay + 5), 0)
        XCTAssertEqual(WidgetLink.moduleID(try XCTUnwrap(URL(string: mine.link))), "meet_up")
    }

    func testAnythingElseIsRefused() {
        for text in ["", "salut", "plt-fonction:///meet_up", "plt-fonction:///meet_up?c=", "plt-fonction:///meet_up?c=AQID", "plt-fonction:///meet_up?c=" + String(repeating: "A", count: 400), "plt-fonction:///pay?c=AQ"] {
            XCTAssertNil(MeetCode.find(in: text), text)
        }
        let good: MeetCode = code("A", [])
        XCTAssertNil(MeetCode(token: String(good.token.dropLast(4)), name: "A"))
        XCTAssertEqual(MeetCode(token: good.token, name: String(repeating: "x", count: 90))?.name.count, FirstName.maxLength)
    }

    func testCommonMomentsAndTheBestOne() {
        let now: Date = dec(14, 7)
        // Lundi 14 : elle finit à 17 h, moi à 20 h. Samedi 19 : libres tous les deux dès 14 h.
        let me: MeetCode = code("Moi", [span(14, 8, 14, 20), span(19, 8, 19, 14)], unknown: [15, 16, 17, 18])
        let lea: MeetCode = code("Léa", [span(14, 9, 14, 17), span(19, 10, 19, 12)], unknown: [20])
        let slots: [MeetSlot] = MeetUp.all([me, lea], now: now, calendar: paris)
        XCTAssertEqual(slots.first.map { MeetUp.hoursText($0) }, "dès 20:00")
        XCTAssertFalse(slots.contains { $0.day == me.firstDay + 6 || $0.day == me.firstDay + 1 })
        let best: MeetSlot? = MeetUp.best(slots, now: now, calendar: paris)
        XCTAssertEqual(best.map { MeetUp.proposal($0, now: now, calendar: paris) }, "On se voit samedi 19 décembre dès 14:00 ?")
        XCTAssertEqual(best?.start(paris), dec(19, 14))
        XCTAssertEqual(best?.end(paris), dec(20, 0))
    }

    func testTodayOnlyCountsWhatIsLeft() {
        let now: Date = dec(14, 21, 10)
        let slots: [MeetSlot] = MeetUp.slots([code("A", [], now: now)], day: MeetCode.dayNumber(now, calendar: paris), now: now, calendar: paris)
        XCTAssertEqual(slots.map { MeetUp.hoursText($0) }, ["dès 21:30"])
        XCTAssertEqual(slots.map { MeetUp.dayText($0.day, now: now, calendar: paris) }, ["Aujourd'hui"])
        XCTAssertEqual(MeetUp.slots([code("A", [], now: now)], day: MeetCode.dayNumber(now, calendar: paris), now: dec(14, 23), calendar: paris), [])
        XCTAssertEqual(MeetUp.people(["Léa", "", "Tom"]), "Léa, ton pote et Tom")
        XCTAssertEqual(MeetUp.everyone(["Léa", "Tom"]), "Toi, Léa et Tom")
        XCTAssertEqual(MeetUp.everyone(["Léa"]), "Toi et Léa")
    }

    func testANewCodeReplacesTheOldOne() {
        var data: MeetData = MeetData()
        data.receive(code("Léa", []))
        data.receive(code("Tom", []))
        data.receive(code("lea", [span(14, 9, 14, 17)]))
        XCTAssertEqual(data.friends.map { $0.name }, ["Léa", "Tom"])
        XCTAssertEqual(data.friends.map { $0.isOn }, [true, false])
        XCTAssertNotEqual(data.friends[0].code?.mask(on: code("", []).firstDay), 0)
        XCTAssertFalse(data.friends[0].isOver(now: dec(20, 9), calendar: paris))
        XCTAssertTrue(data.friends[0].isOver(now: dec(29, 9), calendar: paris))
    }
}
