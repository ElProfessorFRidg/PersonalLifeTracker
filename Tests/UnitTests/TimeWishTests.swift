import XCTest
@testable import PersonalLifeTracker

/// « 2h de sport jeudi » : la durée se lit, et le trou se trouve entre le taf et les cours.
final class TimeWishTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    /// Un mercredi, 14 h.
    private var now: Date { return makeDate(cal, 2027, 1, 13, 14, 0) }

    private func read(_ line: String) -> TimeWish? { return TimeWish.read(line, jobs: ["Carrefour"], now: now, calendar: cal) }

    func testReadsADuration() {
        let sport: TimeWish? = read("2h de sport jeudi")
        XCTAssertEqual(sport?.name, "Sport")
        XCTAssertEqual(sport?.minutes, 120)
        XCTAssertEqual(sport?.days, [makeDate(cal, 2027, 1, 14, 0, 0)])
        XCTAssertEqual(read("trouve-moi 1h30 pour réviser la philo ce week-end").map { "\($0.name) \($0.minutes) \($0.days.count)" }, "Réviser la philo 90 2")
        XCTAssertEqual(read("45 min de guitare demain")?.minutes, 45)
        XCTAssertEqual(read("cale une heure et demie de ménage")?.days.count, 7)
        XCTAssertEqual(read("quand est-ce que je peux caler 2h de sport cette semaine ?")?.name, "Sport")
        XCTAssertEqual(read("3h de maths cette semaine")?.days.count, 5)
        XCTAssertEqual(read("2h de baby-sitting vendredi soir").map { "\($0.name) \($0.hours) \($0.days == [makeDate(cal, 2027, 1, 15, 0, 0)])" }, "Baby sitting 18...23 true")
        XCTAssertEqual(read("sport 2h jeudi")?.name, "Sport")
        XCTAssertEqual(read("3h avec Léa samedi")?.name, "Avec Léa")
        XCTAssertEqual(read("deux heures de courses demain après-midi")?.hours, 13...19)
        for other in ["2h de taf jeudi", "8h de cours demain", "30 min de retard demain", "2h de Carrefour samedi", "2h de sport", "foot jeudi 18h", "20h de concert le 3", "j'ai fait 2h de sport", "maths 14h demain", "2h de conduite mardi", "fini 2h jeudi", "10h de sommeil demain"] { XCTAssertNil(read(other), other) }
    }

    func testFindsTheGap() {
        guard let wish = read("2h de sport jeudi") else { return XCTFail("Une durée") }
        func hours(_ facts: AppFacts) -> [Int] { return wish.options(facts: facts, now: now, calendar: cal).map { cal.component(.hour, from: $0) } }
        XCTAssertEqual(hours(AppFacts()).first, 18)
        XCTAssertLessThanOrEqual(hours(AppFacts()).count, 4)
        var busy: AppFacts = AppFacts()
        busy.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 14, 16, 0), end: makeDate(cal, 2027, 1, 14, 21, 0), activity: .work)]
        // Le taf commence à 16 h : fini une demi-heure avant.
        XCTAssertEqual(wish.options(facts: busy, now: now, calendar: cal).first, makeDate(cal, 2027, 1, 14, 13, 30))
        busy.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 14, 8, 0), end: makeDate(cal, 2027, 1, 14, 21, 30), activity: .work)]
        XCTAssertTrue(wish.options(facts: busy, now: now, calendar: cal).isEmpty)
    }

    /// Sur plusieurs jours, le jour libre passe avant le jour chargé, et rien n'est dans le passé.
    func testPicksTheFreeDay() {
        guard let wish = read("2h de ménage cette semaine") else { return XCTFail("Une durée") }
        var facts: AppFacts = AppFacts()
        facts.shifts = [13, 14, 16].map { ShiftFact(start: makeDate(cal, 2027, 1, $0, 16, 0), end: makeDate(cal, 2027, 1, $0, 21, 0), activity: .work) }
        let options: [Date] = wish.options(facts: facts, now: now, calendar: cal)
        XCTAssertEqual(options.first, makeDate(cal, 2027, 1, 15, 14, 0))
        XCTAssertTrue(options.allSatisfy { $0 > now })
        XCTAssertEqual(Set(options).count, options.count)
        guard case .time? = QuickWish.read("2h de sport jeudi", categories: [], isRunning: false, now: now, calendar: cal) else { return XCTFail("La recherche") }
        guard case .moment(let moment)? = SaidNote.read("2h de sport jeudi", facts: AppFacts(), categories: [], subjects: [], now: now, calendar: cal) else { return XCTFail("Siri") }
        XCTAssertEqual(moment.end.timeIntervalSince(moment.start), 7_200)
    }
}
