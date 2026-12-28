import XCTest
@testable import PersonalLifeTracker

/// Trois nuits par semaine, lundi à mercredi, de 21 h à 7 h. Il est 3 h 15, la nuit de mardi tourne.
final class AskNightsTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(calendar, 2027, 1, 6, 3, 15) }

    private func facts(planned: Bool = true) -> AppFacts {
        let ward: PlaceFact = PlaceFact(id: UUID(), name: "L'hôpital", type: .taf, latitude: 48, longitude: 2)
        var facts: AppFacts = AppFacts()
        facts.places = [ward]
        facts.contracts = [ContractFact(kind: .cdi, start: makeDate(calendar, 2025, 9, 1, 0, 0), weeklyHours: 35, hourlyGross: 15.4, placeIDs: [ward.id])]
        for week in 0..<22 {
            for day in 0..<3 {
                guard let start = calendar.date(byAdding: .day, value: 7 * week + day, to: makeDate(calendar, 2026, 9, 7, 21, 0)) else { continue }
                // La nuit du 14 décembre a duré plus longtemps.
                let end: Date = start.addingTimeInterval((calendar.isDate(start, inSameDayAs: makeDate(calendar, 2026, 12, 14, 12, 0)) ? 11 : 10) * 3_600)
                if end < now {
                    facts.sessions.append(SessionFact(activity: .work, start: start, end: end, placeID: ward.id))
                } else {
                    if start < now { facts.sessions.append(SessionFact(activity: .work, start: start, end: nil, placeID: ward.id)) }
                    if planned { facts.shifts.append(ShiftFact(start: start, end: end, activity: .work, placeID: ward.id)) }
                }
            }
        }
        return facts
    }

    private func ask(_ question: String, planned: Bool = true) -> String {
        return AskRules.answer(question, facts: facts(planned: planned), now: now, calendar: calendar) { (amount: Double) -> String in "\(amount) €" }.text
    }

    func testCountsNights() {
        XCTAssertEqual(ask("combien de nuits en décembre"), "14 nuits en décembre 2026.")
        XCTAssertEqual(ask("combien de nuits ce mois-ci"), "2 nuits ce mois-ci, et 10 prévues.")
        XCTAssertEqual(ask("combien de nuits ce mois-ci", planned: false), "2 nuits ce mois-ci.")
        XCTAssertEqual(ask("combien de nuits d'affilée"), "3 nuits, du lundi 4 janvier au mercredi 6 janvier.")
        XCTAssertEqual(ask("la nuit la plus longue"), "11 h, celle du lundi 14 décembre.")
        XCTAssertEqual(ask("ma dernière nuit"), "Lundi 4 janvier, de 21:00 à 07:00.")
    }

    func testDuringTheNight() {
        XCTAssertEqual(ask("la relève"), "À 07:00, quand tu finis.")
        XCTAssertEqual(ask("je suis là depuis combien de temps"), "6 h 15, depuis 21:00.")
        XCTAssertEqual(ask("combien d'heures hier"), "10 h de taf hier.")
    }

    func testRightsAndPast() {
        XCTAssertTrue(ask("astreinte payée").hasPrefix("Une compensation"))
        XCTAssertTrue(ask("repos de sécurité").hasPrefix("11 h de repos"))
        XCTAssertTrue(ask("on m'a rappelée sur mon repos").hasPrefix("Regarde ce que ça te rapporte"))
        XCTAssertFalse(ask("le 31 je bossais ?").contains("janvier"), ask("le 31 je bossais ?"))
        XCTAssertEqual(ask("combien de jours fériés j'ai bossé"), "1 sur un an.")
    }

    /// Un service qui finit à 1 h n'est pas une nuit.
    func testALateEveningIsNotANight() {
        XCTAssertFalse(AskNights.isNight(ShiftFact(start: makeDate(calendar, 2027, 1, 5, 18, 0), end: makeDate(calendar, 2027, 1, 6, 1, 0), activity: .work), calendar: calendar))
        XCTAssertTrue(AskNights.isNight(ShiftFact(start: makeDate(calendar, 2027, 1, 6, 0, 30), end: makeDate(calendar, 2027, 1, 6, 8, 0), activity: .work), calendar: calendar))
    }
}
