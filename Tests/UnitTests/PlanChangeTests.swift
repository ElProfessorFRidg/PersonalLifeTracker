import XCTest
@testable import PersonalLifeTracker

/// Changer un créneau d'une phrase : le bon créneau, la bonne heure, et rien quand la phrase dit autre chose.
final class PlanChangeTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    /// Mardi 12 janvier 2027, 10 h.
    private var now: Date { return at(12, 10) }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { return makeDate(cal, 2027, 1, day, hour, minute) }

    private var facts: AppFacts {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: at(12, 18), end: at(12, 22)), ShiftFact(start: at(14, 9), end: at(14, 17)),
                        ShiftFact(start: at(15, 15), end: at(15, 16), activity: .personal, note: "Dentiste"),
                        ShiftFact(start: at(16, 10), end: at(16, 13)), ShiftFact(start: at(16, 15), end: at(16, 19)), ShiftFact(start: at(20, 9), end: at(20, 14))]
        facts.sessions = [SessionFact(activity: .work, start: at(9, 10), end: at(9, 18))]
        return facts
    }

    private func read(_ line: String) -> String {
        guard case .wish(.plan(let change)) = AskReading.read(line, facts: facts, categories: [], subjects: [], now: now, calendar: cal) else { return "rien" }
        return change.title(calendar: cal) + (change.moved == nil ? ", enlevé" : "")
    }

    func testCancel() {
        for line in ["annule jeudi", "annule mon taf de jeudi", "je bosse pas jeudi", "je travaille plus jeudi finalement", "le patron a annulé jeudi", "Jeudi c'est annulé", "jeudi c'est mort", "j'ai plus mon créneau de jeudi"] {
            XCTAssertEqual(read(line), "Taf, jeudi 14 janvier, 09:00 à 17:00, enlevé", line)
        }
        XCTAssertEqual(read("le dentiste est annulé"), "Dentiste, vendredi 15 janvier, 15:00 à 16:00, enlevé")
        XCTAssertEqual(read("je bosse pas samedi"), "Taf, samedi 16 janvier, 10:00 à 13:00, 15:00 à 19:00, enlevé", "Une journée coupée part entière")
        XCTAssertEqual(read("annule mon prochain taf"), "Taf, mardi 12 janvier, 18:00 à 22:00, enlevé")
    }

    func testMove() {
        XCTAssertEqual(read("décale jeudi d'une heure"), "Taf, jeudi 14 janvier, 10:00 à 18:00")
        XCTAssertEqual(read("avance le dentiste d'une demi-heure"), "Dentiste, vendredi 15 janvier, 14:30 à 15:30")
        XCTAssertEqual(read("décale le dentiste à 16h"), "Dentiste, vendredi 15 janvier, 16:00 à 17:00")
        XCTAssertEqual(read("déplace le dentiste à lundi 9h30"), "Dentiste, lundi 18 janvier, 09:30 à 10:30")
        XCTAssertEqual(read("décale mon taf de jeudi à dimanche"), "Taf, dimanche 17 janvier, 09:00 à 17:00")
        XCTAssertEqual(read("jeudi c'est 11h 20h finalement"), "Taf, jeudi 14 janvier, 11:00 à 20:00")
    }

    func testOneEnd() {
        XCTAssertEqual(read("je finis à 15h jeudi"), "Taf, jeudi 14 janvier, 09:00 à 15:00")
        XCTAssertEqual(read("je finis à minuit ce soir"), "Taf, mardi 12 janvier, 18:00 à 00:00")
        XCTAssertEqual(read("je commence à 17 h 30 ce soir"), "Taf, mardi 12 janvier, 17:30 à 22:00")
        XCTAssertEqual(read("je commence 1h plus tard jeudi"), "Taf, jeudi 14 janvier, 10:00 à 17:00")
        XCTAssertEqual(read("je finis 2h plus tôt samedi"), "Taf, samedi 16 janvier, 15:00 à 17:00", "La fin du dernier créneau")
    }

    func testNothingToChange() {
        for line in ["je bosse pas dimanche", "je finis à 17h jeudi", "je peux décaler jeudi ?", "je voudrais décaler jeudi", "si je bosse pas jeudi", "annule mes congés", "annule tout", "change le thème", "décale jeudi",
                     "je bosse pas", "je commence à 23h jeudi", "annule concert le 5 mars", "retire le lait de la liste", "combien je gagne si je finis à 15h jeudi"] {
            XCTAssertEqual(read(line), "rien", line)
        }
    }

    func testWordsAroundIt() {
        guard case .plan(let change)? = SaidNote.read("décale samedi au dimanche", facts: facts, categories: [], subjects: [], now: now, calendar: cal) else { return XCTFail("Siri doit comprendre") }
        XCTAssertEqual(change.question(calendar: cal), "Taf, dimanche 17 janvier, 10:00 à 13:00, au lieu de samedi 16 janvier, 10:00 à 13:00. Je change ?")
        XCTAssertEqual(change.symbol(), "calendar.badge.clock")
    }

    /// Un mardi, « du lundi au vendredi » garde les jours qui restent.
    func testAWeekAlreadyStarted() {
        XCTAssertEqual(QuickWish.hours("du lundi au vendredi 9h-17h", now: now, calendar: cal)?.count, 4)
        XCTAssertNil(QuickWish.hours("lundi 9h-9h30", now: at(16, 10), calendar: cal).flatMap { $0.first(where: { $0.end < now }) })
    }

    /// La feuille « Ajouter » ne note que ce qui va sur un jour.
    func testPlanningSheetOnlyTakesDays() {
        func read(_ line: String) -> QuickWish? { return QuickWish.forPlanning(line, facts: facts, now: now, calendar: cal) }
        XCTAssertEqual(read("dimanche 14h 18h"), .slots([DateInterval(start: at(17, 14), end: at(17, 18))]))
        guard case .moment? = read("coiffeur jeudi 18h"), case .plan? = read("annule jeudi"), case .leave? = read("congé du 18 au 20") else { return XCTFail("Un rendez-vous, un changement, un congé") }
        for line in ["acheter du pain", "resto 12 €", "sombre", "maths ex 12 pour jeudi", "je commence", ""] { XCTAssertNil(read(line), line) }
    }

    func testListsAndTests() {
        guard case .groceries(let items)? = QuickWish.read("rappelle-moi d'acheter du pain", categories: [], isRunning: false, now: now, calendar: cal) else { return XCTFail("Les courses") }
        XCTAssertEqual(items.map { $0.name }, ["Pain"])
        guard case .homework(let subject, _, let due)? = QuickWish.read("exam d'anglais le 25", categories: [], isRunning: false, now: now, calendar: cal) else { return XCTFail("L'examen") }
        XCTAssertEqual(subject, "Anglais")
        XCTAssertEqual(due, at(25, 0))
    }
}
