import XCTest
@testable import PersonalLifeTracker

/// « Je suis libre samedi ? » quand rien n'est au planning mais que tu bosses tous les samedis.
final class AskUsualTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    /// Mercredi 6 janvier 2027.
    private var now: Date { return makeDate(calendar, 2027, 1, 6, 10, 0) }
    private let shop: UUID = UUID()

    /// Dix semaines de samedis et dimanches de 9 h à 15 h, notés sans planning.
    private func facts(end: Date? = nil) -> AppFacts {
        var facts: AppFacts = AppFacts()
        facts.places = [PlaceFact(id: shop, name: "Le magasin", type: .taf, latitude: 48, longitude: 2)]
        facts.contracts = [ContractFact(kind: .cdi, start: makeDate(calendar, 2026, 9, 1, 0, 0), end: end, weeklyHours: 12, placeIDs: [shop])]
        for week in 1...10 {
            for day in [2, 3] {
                guard let start = calendar.date(byAdding: .day, value: -7 * week + 7, to: makeDate(calendar, 2027, 1, day, 9, 0)) else { continue }
                facts.sessions.append(SessionFact(activity: .work, start: start, end: start.addingTimeInterval(6 * 3_600), placeID: shop))
            }
        }
        facts.sessions.sort { $0.start < $1.start }
        return facts
    }

    private func ask(_ question: String, _ facts: AppFacts) -> AskAnswer {
        let read: AskAnswer = AskRules.answer(question, facts: facts, now: now, calendar: calendar) { (amount: Double) -> String in "\(amount) €" }
        return AskUsual.completed(read, question: question, facts: facts, now: now, calendar: calendar)
    }

    func testSaysYouUsuallyWork() {
        let saturday: String = "Rien de noté, mais d'habitude tu bosses le samedi, de 09:00 à 15:00."
        for question in ["je suis libre samedi ?", "je bosse samedi ?", "jbosse samedi ?", "je finis à quelle heure samedi ?", "je me lève à quelle heure samedi ?"] {
            XCTAssertEqual(ask(question, facts()).text, saturday, question)
            XCTAssertEqual(ask(question, facts()).basis, AskUsual.basis, question)
        }
        let both: String = "Rien de noté. D'habitude tu bosses :\nSamedi de 09:00 à 15:00\nDimanche de 09:00 à 15:00"
        for question in ["je bosse quand ?", "je bosse ce week-end ?", "je suis libre ce week-end ?", "la semaine prochaine je bosse quand"] {
            XCTAssertEqual(ask(question, facts()).text, both, question)
        }
        // Demandé un jour libre : le voilà, pas la liste des jours bossés.
        XCTAssertEqual(ask("mon prochain jour de repos", facts()).text, "Mercredi 6 janvier, jeudi 7 janvier, vendredi 8 janvier.")
        XCTAssertEqual(ask("mon prochain jour de repos", facts()).basis, "D'après ton planning et tes jours d'habitude.")
    }

    /// Réviser le samedi matin ne se propose pas à qui bosse tous les samedis matin.
    func testStudyTimeAvoidsUsualHours() {
        let likely: [ShiftFact] = LivedShifts.likely(facts(), from: now, days: 7, now: now, calendar: calendar)
        XCTAssertEqual(likely.map { $0.start }, [makeDate(calendar, 2027, 1, 9, 9, 0), makeDate(calendar, 2027, 1, 10, 9, 0)])
        XCTAssertFalse(ask("je peux réviser quand samedi ?", facts()).text.contains("09:00"))
        XCTAssertFalse(ask("je peux réviser quand samedi ?", facts()).text.contains("10:00"))
    }

    func testAFreeDayStaysFree() {
        XCTAssertEqual(ask("je suis libre lundi ?", facts()).text, "Oui, rien de prévu lundi 11 janvier.")
        XCTAssertFalse(ask("j'ai cours samedi ?", facts()).text.contains("d'habitude"))
    }

    /// La semaine a son planning : samedi n'y est pas, donc c'est vraiment libre.
    func testAPlannedWeekIsBelieved() {
        var facts: AppFacts = self.facts()
        facts.shifts = [ShiftFact(start: makeDate(calendar, 2027, 1, 8, 14, 0), end: makeDate(calendar, 2027, 1, 8, 20, 0), activity: .work, placeID: shop)]
        XCTAssertEqual(ask("je suis libre samedi ?", facts).text, "Oui, rien de prévu samedi 9 janvier.")
    }

    func testNothingUsualDuringLeaveOrAfterTheLastDay() {
        var away: AppFacts = facts()
        away.leaves = [LeaveFact(startDay: makeDate(calendar, 2027, 1, 9, 0, 0), endDay: makeDate(calendar, 2027, 1, 10, 0, 0))]
        XCTAssertFalse(ask("je suis libre samedi ?", away).text.contains("d'habitude"))
        XCTAssertEqual(ask("je suis libre samedi ?", facts(end: makeDate(calendar, 2027, 1, 7, 0, 0))).text, "Oui, rien de prévu samedi 9 janvier.")
    }
}
