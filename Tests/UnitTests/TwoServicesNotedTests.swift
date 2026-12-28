import XCTest
@testable import PersonalLifeTracker

/// Service du midi et service du soir : ce qu'on écrit va au bon.
final class TwoServicesNotedTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    private var now: Date { return makeDate(calendar, 2027, 1, 6, 15, 30) }

    /// Du mardi au samedi, 11 h à 15 h puis 18 h 30 à 23 h 30.
    private var bistro: AppFacts {
        let bar: PlaceFact = PlaceFact(id: UUID(), name: "Le Bistrot", type: .taf, latitude: 48, longitude: 2)
        var facts: AppFacts = AppFacts()
        facts.places = [bar]
        facts.contracts = [ContractFact(kind: .cdi, start: makeDate(calendar, 2026, 9, 1, 0, 0), weeklyHours: 39, hourlyGross: 13.5, placeIDs: [bar.id])]
        for back in 0..<120 {
            guard let day = calendar.date(byAdding: .day, value: 4 - back, to: makeDate(calendar, 2027, 1, 6, 0, 0)), (3...7).contains(calendar.component(.weekday, from: day)) else { continue }
            for (from, to) in [(11 * 60, 15 * 60), (18 * 60 + 30, 23 * 60 + 30)] {
                let start: Date = ScheduleTextParser.date(day: day, minutes: from, calendar: calendar)
                let end: Date = ScheduleTextParser.date(day: day, minutes: to, calendar: calendar)
                if end < now {
                    facts.sessions.insert(SessionFact(activity: .work, start: start, end: end, placeID: bar.id), at: 0)
                } else {
                    facts.shifts.insert(ShiftFact(start: start, end: end, activity: .work, placeID: bar.id), at: 0)
                }
            }
        }
        facts.sessions.sort { $0.start < $1.start }
        facts.shifts.sort { $0.start < $1.start }
        return facts
    }

    private var nurse: AppFacts {
        var facts: AppFacts = AppFacts()
        for week in 0..<16 {
            for day in 0..<3 {
                guard let start = calendar.date(byAdding: .day, value: 7 * week + day, to: makeDate(calendar, 2026, 9, 14, 21, 0)) else { continue }
                facts.sessions.append(SessionFact(activity: .work, start: start, end: start.addingTimeInterval(36_000)))
            }
        }
        return facts
    }

    private func told(_ line: String) -> String {
        guard case .change(let change)? = AskReading.correction(line, facts: bistro, now: now, calendar: calendar) else { return "rien" }
        return change.summary
    }

    private func wish(_ line: String, _ facts: AppFacts) -> QuickWish? {
        return QuickWish.read(line, categories: ["Repas"], facts: facts, isRunning: false, now: now, calendar: calendar)
    }

    private func slots(_ line: String, _ facts: AppFacts) -> [String] {
        guard case .slots(let found)? = wish(line, facts) else { return [] }
        return found.map { "\(calendar.component(.day, from: $0.start)) \(Formatting.clock($0.start, calendar: calendar))-\(Formatting.clock($0.end, calendar: calendar))" }
    }

    func testTheRightServiceMoves() {
        XCTAssertEqual(told("ce midi j'ai fini à 15h20"), "Je mets la fin de ta session de taf du mercredi 6 janvier à 15:20 ?")
        XCTAssertEqual(told("hier midi j'ai fini à 15h30"), "Je mets la fin de ta session de taf du mardi 5 janvier à 15:30 ?")
        XCTAssertEqual(told("j'ai commencé à 11h30 hier midi"), "Je mets le début de ta session de taf du mardi 5 janvier à 11:30 ?")
        XCTAssertEqual(told("hier soir j'ai fini à 1h"), "Je mets la fin de ta session de taf du mardi 5 janvier à 01:00 ?")
        XCTAssertEqual(told("on a fermé à 1h hier"), "Je mets la fin de ta session de taf du mardi 5 janvier à 01:00 ?")
        XCTAssertEqual(told("on a ouvert à 10h30 ce matin"), "Je mets le début de ta session de taf du mercredi 6 janvier à 10:30 ?")
        XCTAssertEqual(told("j'ai mangé 30 min ce midi"), "J'ajoute une pause de 30 min à ta session du mercredi 6 janvier ?")
        XCTAssertEqual(told("j'ai fini à midi"), "Je mets la fin de ta session de taf du mercredi 6 janvier à 12:00 ?")
    }

    func testUsualPartsFillTheHours() {
        XCTAssertEqual(slots("dimanche midi et soir", bistro), ["10 11:00-15:00", "10 18:30-23:30"])
        XCTAssertEqual(slots("je bosse du soir dimanche", bistro), ["10 18:30-23:30"])
        XCTAssertEqual(slots("je suis de nuit la semaine prochaine", nurse), ["11 21:00-07:00", "12 21:00-07:00", "13 21:00-07:00"])
        XCTAssertEqual(slots("nuit du 14 au 15", nurse), ["14 21:00-07:00"])
        XCTAssertEqual(slots("nuit du 31 janvier au 1er février", nurse), ["31 21:00-07:00"])
        // Rien d'habituel le matin, une question, un jour déjà au planning : on ne note pas.
        XCTAssertEqual(slots("je suis du matin lundi", nurse), [])
        XCTAssertEqual(slots("nuit lundi ?", nurse), [])
        XCTAssertEqual(slots("samedi midi et soir", bistro), [])
    }

    func testOneNightIsNotTwo() {
        XCTAssertEqual(slots("nuit du 14 au 15 21h 7h", nurse), ["14 21:00-07:00"])
        XCTAssertEqual(slots("nuit de lundi à mardi 21h 7h", nurse), ["11 21:00-07:00"])
        XCTAssertEqual(PlanningMessageParser.oneNight("nuit du 14 au 17 21h 7h"), "nuit du 14 au 17 21h 7h")
    }

    func testTipsAndOneServiceLess() {
        XCTAssertEqual(wish("40 de pourboire ce midi", bistro), .tip(cents: 4_000, day: nil))
        guard case .plan(let change)? = wish("demain que le soir", bistro) else { return XCTFail("rien") }
        XCTAssertEqual(change.shifts.map { calendar.component(.hour, from: $0.start) }, [11])
    }
}
