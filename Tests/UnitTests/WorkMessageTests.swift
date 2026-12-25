import XCTest
@testable import PersonalLifeTracker

final class WorkMessageTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { return makeDate(cal, 2026, 12, day, hour, minute) }

    private func known(_ shifts: [ShiftFact], sessions: [SessionFact] = [], now: Date) -> WorkMessageFacts {
        var facts: AppFacts = AppFacts()
        facts.shifts = shifts
        facts.sessions = sessions
        return WorkMessageFacts.make(facts: facts, boss: "Karim", me: "Léa", now: now, calendar: cal)
    }

    private func text(_ kind: WorkMessageKind, _ facts: WorkMessageFacts, formal: Bool = false, now: Date) -> String {
        return WorkMessage.text(kind, facts: facts, formal: formal, delay: 10, day: at(26, 0), now: now, calendar: cal)
    }

    func testLateSaysWhenYouArrive() {
        let shift: ShiftFact = ShiftFact(start: at(17, 14), end: at(17, 19))
        // Avant l'heure : le retard part du créneau. Après : de maintenant.
        XCTAssertEqual(text(.late, known([shift], now: at(17, 13, 40)), now: at(17, 13, 40)),
                       "Salut Karim,\nJe vais avoir 10 min de retard, j'arrive vers 14:10. Pardon pour l'attente !")
        XCTAssertTrue(text(.late, known([shift], now: at(17, 14, 5)), formal: true, now: at(17, 14, 5)).contains("j'arriverai vers 14:15"))
        XCTAssertEqual(known([shift], now: at(17, 13, 40)).likely(now: at(17, 13, 40), calendar: cal), .late)
    }

    func testTransportSaysThePriceAndTheShare() {
        var facts: WorkMessageFacts = known([], now: at(17, 9))
        XCTAssertFalse(text(.transport, facts, now: at(17, 9)).contains("€"))
        facts.passCents = 7300
        facts.refundCents = 3129
        let message: String = text(.transport, facts, formal: true, now: at(17, 9)).replacingOccurrences(of: "\u{00A0}", with: " ")
        XCTAssertTrue(message.contains("à 73 € par mois") || message.contains("à 73,00 € par mois"), message)
        XCTAssertTrue(message.contains("31,29 € par mois"), message)
    }

    func testAdvanceSaysTheHoursAlreadyDone() {
        let done: SessionFact = SessionFact(start: at(16, 14), end: at(16, 19))
        XCTAssertEqual(text(.advance, known([], sessions: [done], now: at(17, 9)), now: at(17, 9)).replacingOccurrences(of: "\u{00A0}", with: " "),
                       "Salut Karim,\nEst-ce que je pourrais avoir un acompte sur ma paie de décembre ? J'ai déjà fait 5 h ce mois-ci. Merci !")
        XCTAssertFalse(text(.advance, known([], now: at(17, 9)), now: at(17, 9)).contains("déjà"))
    }

    func testStartedShiftWithASessionIsNotLate() {
        let today: ShiftFact = ShiftFact(start: at(17, 14), end: at(17, 19)), next: ShiftFact = ShiftFact(start: at(18, 9), end: at(18, 12))
        let session: SessionFact = SessionFact(activity: .work, start: at(17, 13, 58), end: nil, placeID: nil)
        XCTAssertEqual(known([next, today], sessions: [session], now: at(17, 14, 30)).shift, next)
        XCTAssertEqual(known([next, today], now: at(17, 14, 30)).shift, today)
    }

    func testSickNamesTheShift() {
        let facts: WorkMessageFacts = known([ShiftFact(start: at(18, 9), end: at(18, 12))], now: at(17, 20))
        XCTAssertTrue(text(.sick, facts, now: at(17, 20)).contains("venir demain de 09:00 à 12:00."))
        XCTAssertFalse(text(.sick, known([], now: at(17, 20)), now: at(17, 20)).contains("demain"))
    }

    func testPlanningAndPayNameTheirDates() {
        // Jeudi 17 : la semaine du 21 n'a rien.
        let facts: WorkMessageFacts = known([ShiftFact(start: at(18, 9), end: at(18, 12))], now: at(17, 20))
        XCTAssertTrue(text(.schedule, facts, now: at(17, 20)).contains("le planning de la semaine du 21 décembre ?"))
        XCTAssertTrue(text(.pay, facts, now: at(17, 20)).contains("ma paie de novembre."))
        var october: WorkMessageFacts = facts
        october.month = makeDate(cal, 2026, 10, 1, 0, 0)
        october.monthMinutes = 90
        XCTAssertTrue(text(.missingHours, october, formal: true, now: at(17, 20)).contains("ma paie d'octobre. J'ai noté 1 h 30."))
        XCTAssertTrue(text(.pay, october, formal: true, now: at(17, 20)).hasSuffix("\nLéa"))
    }

    func testEveryMessageReadsWell() {
        for facts in [known([], now: at(17, 9)), known([ShiftFact(start: at(17, 14), end: at(17, 19))], now: at(17, 9))] {
            for kind in WorkMessageKind.allCases {
                for formal in [true, false] {
                    let line: String = text(kind, facts, formal: formal, now: at(17, 9))
                    XCTAssertFalse(line.contains("  ") || line.contains(" .") || line.contains(" ,") || line.contains("0 h"), line)
                    XCTAssertFalse(line.contains("\u{2014}"), line)
                    XCTAssertEqual(line.hasPrefix("Bonjour,"), formal, line)
                    if formal { XCTAssertNil(line.range(of: "\\b(tu|te|ton|ta)\\b", options: .regularExpression), line) }
                }
            }
        }
    }

    func testSiriAsksOnce() throws {
        let defaults: UserDefaults = try XCTUnwrap(UserDefaults(suiteName: "WorkMessageTests"))
        defer { defaults.removePersistentDomain(forName: "WorkMessageTests") }
        WorkMessageAsk.save("sick", defaults: defaults)
        XCTAssertEqual(WorkMessageAsk.take(defaults: defaults), .sick)
        XCTAssertNil(WorkMessageAsk.take(defaults: defaults))
        WorkMessageAsk.save("inconnu", defaults: defaults)
        XCTAssertNil(WorkMessageAsk.take(defaults: defaults))
    }
}
