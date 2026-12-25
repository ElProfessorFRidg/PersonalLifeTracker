import XCTest
@testable import PersonalLifeTracker

/// Les rappels disent ce qui vient. 2026-11-16 est un lundi.
final class WeekAheadRulesTests: XCTestCase {
    private var cal: Calendar {
        var c: Calendar = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? .current
        c.firstWeekday = 2
        return c
    }

    private func day(_ d: Int, _ h: Int = 0, _ m: Int = 0) -> Date {
        return cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: m)) ?? Date(timeIntervalSince1970: 0)
    }

    private func shift(_ d: Int, _ from: Int, _ to: Int, _ kind: ActivityType = .work) -> ShiftFact {
        return ShiftFact(start: day(d, from), end: day(d, to), activity: kind)
    }

    private func facts(_ list: [ShiftFact]) -> AppFacts {
        var f: AppFacts = AppFacts()
        f.shifts = list
        return f
    }

    func testWeekendReminderSaysWhatIsPlanned() {
        let r: ModuleReminder? = WeekAheadRules.weekend(facts: facts([shift(21, 10, 18)]), selected: [6, 7], hour: 18, now: day(16, 9), calendar: cal)
        XCTAssertEqual(r?.date, day(20, 18))
        XCTAssertEqual(r?.body, "Samedi : Taf 10:00 à 18:00. Dimanche : rien de prévu.")
    }

    func testDuringTheWeekendTheNextOneIsScheduled() {
        let list: AppFacts = facts([shift(22, 10, 18), shift(28, 9, 13)])
        for now in [day(20, 19), day(21, 12), day(22, 12)] {
            let r: ModuleReminder? = WeekAheadRules.weekend(facts: list, selected: [6, 7], hour: 18, now: now, calendar: cal)
            XCTAssertEqual(r?.date, day(27, 18), "\(now)")
            XCTAssertEqual(r?.body, "Samedi : Taf 09:00 à 13:00. Dimanche : rien de prévu.")
        }
        XCTAssertNil(WeekAheadRules.weekend(facts: list, selected: [], hour: 18, now: day(16), calendar: cal))
    }

    func testSundayTellsTheComingWeek() {
        let list: AppFacts = facts([shift(23, 8, 12, .education), shift(24, 18, 21), shift(26, 18, 21), shift(18, 9, 17)])
        let r: ModuleReminder? = WeekAheadRules.week(facts: list, hour: 18, now: day(16, 9), calendar: cal)
        XCTAssertEqual(r?.date, day(22, 18))
        XCTAssertEqual(r?.body, "6 h de taf sur 2 jours, 4 h de cours. Ça commence lundi, Cours à 08:00.")
        XCTAssertNil(WeekAheadRules.week(facts: list, hour: 18, now: day(22, 19), calendar: cal), "semaine d'après vide : silence")
        XCTAssertNil(WeekAheadRules.week(facts: facts([]), hour: 18, now: day(16, 9), calendar: cal))
    }

    func testHolidaySaysIfYouWork() {
        XCTAssertEqual(WeekAheadRules.holiday(day(19), facts: facts([shift(19, 9, 13)]), calendar: cal), "Jeudi : Taf 09:00 à 13:00.")
        XCTAssertEqual(WeekAheadRules.holiday(day(19), facts: facts([shift(20, 9, 13)]), calendar: cal), "Jeudi : rien de prévu.")
        XCTAssertTrue(WeekAheadRules.holiday(day(19), facts: facts([shift(17, 9, 13)]), calendar: cal).hasSuffix("Pas encore de planning."))
    }

    /// 21 novembre 2026 : un samedi. La phrase dit d'où à où tu es libre.
    func testTheLongestFreeTimeOfTheWeekend() {
        let block: [Date] = [day(21), day(22)]
        func free(_ list: [ShiftFact], now: Date? = nil) -> String? {
            return WeekAheadRules.free(block, facts: facts(list), now: now ?? day(19, 9), calendar: cal)
        }
        XCTAssertNil(free([]))
        XCTAssertEqual(free([shift(21, 10, 18), shift(23, 18, 21)]), "Libre de samedi 18:00 à lundi 18:00")
        XCTAssertEqual(free([shift(20, 14, 20), shift(22, 10, 14), shift(24, 9, 12)]), "Libre de dimanche 14:00 à mardi 09:00")
        XCTAssertEqual(free([shift(21, 8, 12)]), "Libre dès samedi 12:00")
        XCTAssertEqual(free([shift(23, 8, 12)]), "Libre jusqu'à lundi 08:00")
        // Déjà libre : l'heure de début ne sert plus.
        XCTAssertEqual(free([shift(21, 10, 18), shift(23, 18, 21)], now: day(22, 9)), "Libre jusqu'à lundi 18:00")
    }

    /// Le ciel va de 6 h à minuit. Une nuit commencée la veille ou finie le lendemain s'arrête au bord.
    func testTheSkyShowsWhatHidesTheDay() {
        let night: ShiftFact = ShiftFact(start: day(21, 22), end: day(22, 7), activity: .work)
        let days: [DaySky] = DaySky.days([day(21), day(22)], shifts: [night, shift(21, 9, 15, .education)], now: day(21, 15), calendar: cal)
        XCTAssertEqual(days.map { $0.name }, ["Samedi", "Dimanche"])
        XCTAssertEqual(days[0].blocks.map { $0.start }, ["09:00", "22:00"])
        XCTAssertEqual(days[0].blocks[0].range.lowerBound, 3.0 / 18, accuracy: 0.001)
        XCTAssertEqual(days[0].blocks[1].range.upperBound, 1, accuracy: 0.001)
        XCTAssertEqual(days[0].now ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(days[1].blocks.map { $0.start }, [""])
        XCTAssertEqual(days[1].blocks[0].range.upperBound, 1.0 / 18, accuracy: 0.001)
        XCTAssertNil(days[1].now)
    }
}
