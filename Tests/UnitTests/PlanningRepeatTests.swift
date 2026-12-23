import XCTest
@testable import PersonalLifeTracker

/// « Mêmes horaires que la semaine dernière » : on recopie ce qui est noté, avec les exceptions du message.
final class PlanningRepeatTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris") ?? .current
        c.locale = Locale(identifier: "fr_FR")
        return c
    }()

    /// Mercredi 23 décembre 2026, 7 h.
    private var now: Date { return makeDate(cal, 2026, 12, 23, 7, 0) }

    private func slot(_ day: Int, _ from: Int, _ to: Int, month: Int = 12) -> DateInterval {
        return DateInterval(start: makeDate(cal, 2026, month, day, from, 0), end: makeDate(cal, 2026, month, day, to, 0))
    }

    /// Semaine du 14 : mercredi, samedi, dimanche. Semaine du 21 : samedi.
    private var known: [DateInterval] { return [slot(16, 14, 18), slot(19, 10, 18), slot(20, 9, 13), slot(26, 12, 20)] }

    private func read(_ text: String, week: Date? = nil, now: Date? = nil) -> PlanningMessageParser.Result {
        return PlanningMessageParser.read(text, week: week ?? self.now, calendar: cal, now: now ?? self.now, guessesWeek: week == nil, known: known)
    }

    private func shown(_ result: PlanningMessageParser.Result) -> [String] {
        return result.entries.flatMap { (e: PlanningMessageParser.Entry) -> [String] in
            e.ranges.map { "\(cal.component(.day, from: e.day)) \($0.startMinutes / 60)-\($0.endMinutes / 60)" }
        }
    }

    func testSameAsLastWeek() {
        for text in ["Salut, mêmes horaires que la semaine dernière", "pareil que la semaine passée stp", "Comme la semaine dernière !",
                     "On fait les mêmes heures que la sem dernière", "Idem semaine dernière"] {
            XCTAssertEqual(shown(read(text)), ["23 14-18", "26 10-18", "27 9-13"], text)
        }
    }

    func testExceptions() {
        XCTAssertEqual(shown(read("Mêmes horaires que la semaine dernière sauf samedi 10h-14h")), ["23 14-18", "26 10-14", "27 9-13"])
        XCTAssertEqual(shown(read("Même planning que la semaine dernière mais pas le dimanche")), ["23 14-18", "26 10-18"])
        XCTAssertEqual(shown(read("Comme la semaine dernière sauf mercredi et dimanche")), ["26 10-18"])
        XCTAssertEqual(shown(read("Même planning que la semaine dernière et en plus jeudi 9h-12h")), ["23 14-18", "24 9-12", "26 10-18", "27 9-13"])
    }

    func testNextWeekLikeThisOne() {
        XCTAssertEqual(shown(read("La semaine prochaine mêmes horaires que cette semaine")), ["2 12-20"])
        XCTAssertEqual(shown(read("Semaine prochaine : comme d'hab")), ["2 12-20"])
    }

    /// Dimanche soir, « la semaine dernière » est celle qui se termine et le message parle de lundi.
    func testReceivedOnSundayEvening() {
        XCTAssertEqual(shown(read("Mêmes horaires que la semaine dernière", now: makeDate(cal, 2026, 12, 27, 21, 0))), ["2 12-20"])
    }

    func testNothingToCopySaysSo() {
        let result = read("Mêmes horaires que la semaine dernière", week: makeDate(cal, 2027, 3, 1, 0, 0))
        XCTAssertTrue(result.entries.isEmpty)
        XCTAssertEqual(result.emptySource, makeDate(cal, 2027, 2, 22, 0, 0))
    }

    func testOrdinaryMessagesAreLeftAlone() {
        XCTAssertEqual(shown(read("Tu bosses samedi 10h-18h, pareil dimanche")).first, "26 10-18")
        XCTAssertNil(PlanningRepeat.find("La semaine dernière t'as oublié ton badge. Samedi 10h-18h", week: now, guessesWeek: true, known: known, now: now, calendar: cal))
        XCTAssertNil(PlanningRepeat.find("Comme convenu samedi 10h-18h", week: now, guessesWeek: true, known: known, now: now, calendar: cal))
    }
}
