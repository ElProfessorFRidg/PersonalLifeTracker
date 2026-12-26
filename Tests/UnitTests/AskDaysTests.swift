import XCTest
@testable import PersonalLifeTracker

/// « J'ai quoi », « je suis libre » : tout ce qui est posé compte, pas seulement le taf.
final class AskDaysTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    /// Mardi 12 janvier 2027, 10 h.
    private var now: Date { return makeDate(cal, 2027, 1, 12, 10, 0) }

    private func ask(_ question: String, leaves: [LeaveFact] = [], bigDays: [BigDay] = [], classes: [ClassSlot] = []) -> String {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: makeDate(cal, 2027, 1, 13, 17, 0), end: makeDate(cal, 2027, 1, 13, 21, 0)),
                        ShiftFact(start: makeDate(cal, 2027, 1, 16, 14, 0), end: makeDate(cal, 2027, 1, 16, 16, 0), activity: .personal, note: "Avec Léa")]
        facts.leaves = leaves
        let driving: DrivingData = DrivingData(lessons: [DrivingLesson(start: makeDate(cal, 2027, 1, 13, 14, 0))])
        return AskRules.answer(question, facts: facts, now: now, calendar: cal, classes: classes, bigDays: bigDays, driving: driving, money: { "\($0)" }).text
    }

    func testAPersonalSlotIsSeenAndNamed() {
        XCTAssertEqual(ask("j'ai quoi samedi ?"), "Samedi 16 janvier\n14:00 à 16:00 : Avec Léa")
        XCTAssertEqual(ask("je suis libre samedi ?"), "Pas toute la journée : avec Léa de 14:00 à 16:00.")
        XCTAssertEqual(ask("j'ai quoi demain ?"), "Mercredi 13 janvier\n14:00 à 15:00 : Conduite\n17:00 à 21:00 : Taf")
    }

    func testTheWholeWeek() {
        let maths: ClassSlot = ClassSlot(subject: "Maths", start: makeDate(cal, 2027, 1, 14, 8, 0), end: makeDate(cal, 2027, 1, 14, 10, 0), placeUID: nil)
        let svt: ClassSlot = ClassSlot(subject: "SVT", start: makeDate(cal, 2027, 1, 14, 10, 0), end: makeDate(cal, 2027, 1, 14, 12, 0), placeUID: nil)
        let concert: BigDay = BigDay(name: "Concert", date: makeDate(cal, 2027, 1, 15, 0, 0))
        let off: LeaveFact = LeaveFact(startDay: makeDate(cal, 2027, 1, 17, 0, 0), endDay: makeDate(cal, 2027, 1, 17, 0, 0), kind: "paid")
        XCTAssertEqual(ask("J'ai quoi cette semaine ?", leaves: [off], bigDays: [concert], classes: [maths, svt]), """
        Mercredi 13 janvier : conduite de 14:00 à 15:00, taf de 17:00 à 21:00
        Jeudi 14 janvier : cours de 08:00 à 12:00
        Vendredi 15 janvier : Concert
        Samedi 16 janvier : avec Léa de 14:00 à 16:00
        Dimanche 17 janvier : congé
        """)
        XCTAssertEqual(ask("quoi de prévu ce week-end ?"), "Samedi 16 janvier : avec Léa de 14:00 à 16:00")
        XCTAssertEqual(ask("j'ai quoi la semaine prochaine ?"), "Rien de prévu la semaine prochaine.")
    }

    func testFreeAtAnHourOrAPartOfTheDay() {
        XCTAssertEqual(ask("je suis libre samedi à 14h ?"), "Non : avec Léa de 14:00 à 16:00.")
        XCTAssertEqual(ask("je suis libre samedi à 16h30 ?"), "Oui, t'es libre samedi 16 janvier à 16:30.")
        XCTAssertEqual(ask("je suis libre samedi matin ?"), "Oui, t'es libre samedi 16 janvier le matin.")
        XCTAssertEqual(ask("je suis libre demain soir ?"), "À partir de 21:00 : taf de 17:00 à 21:00.")
    }

    /// Avant, « après-demain » répondait pour demain et « demain soir » pour ce soir.
    func testTomorrowIsNotTheDayAfter() {
        XCTAssertEqual(ask("je bosse après-demain ?"), "Rien de prévu en taf jeudi 14 janvier.")
        XCTAssertEqual(ask("je suis libre après-demain ?"), "Oui, rien de prévu jeudi 14 janvier.")
        XCTAssertEqual(ask("je bosse demain soir ?"), "Mercredi 13 janvier : de 17:00 à 21:00.")
        XCTAssertEqual(ask("je bosse ce soir ?"), "Rien de prévu en taf mardi 12 janvier.")
    }

    /// Le planning écrit ce que tu as noté, pas « Perso ».
    func testAPersonalSlotKeepsItsNote() {
        let shift: ShiftFact = ShiftFact(start: now, end: now.addingTimeInterval(3600), activity: .personal, note: "Révision")
        XCTAssertEqual(PlanningWeekRules.busy(shifts: [shift], classes: [], leaves: [], calendar: cal).map { $0.title }, ["Révision"])
    }
}
