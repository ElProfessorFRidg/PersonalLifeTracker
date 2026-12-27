import XCTest
@testable import PersonalLifeTracker

/// Une phrase coche ou enlève ce qui est déjà noté, et rien d'autre.
final class NotedChangeTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    /// Mardi 12 janvier 2027.
    private var now: Date { return makeDate(cal, 2027, 1, 12, 10, 0) }

    private func day(_ day: Int, _ hour: Int = 0) -> Date { return makeDate(cal, 2027, 1, day, hour, 0) }

    private lazy var noted: NotedThings = {
        return NotedThings(todos: ["Rendre les clés", "Payer le loyer", "Prendre rendez-vous chez le véto", "Appeler Léa", "Faire les courses", "Changer l'ampoule"].map { Todo(text: $0, made: day(1)) },
                           homework: [Homework(subject: "Maths", text: "DM chapitre 4", due: day(14)), Homework(subject: "Anglais", text: "Fiche vocabulaire", due: day(15))],
                           bigDays: [BigDay(name: "Concert de Zoé", date: day(23)), BigDay(name: "Permis", date: day(30))],
                           lessons: [DrivingLesson(start: day(14, 14), minutes: 60), DrivingLesson(start: day(19, 17), minutes: 60)])
    }()

    private func title(_ line: String) -> String? {
        return NotedChange.read(line, in: noted, now: now, calendar: cal)?.title(calendar: cal)
    }

    func testDone() {
        let expected: [(String, String)] = [
            ("j'ai rendu les clés", "Rendre les clés"), ("J'ai payé le loyer", "Payer le loyer"), ("le loyer c'est fait", "Payer le loyer"), ("j'ai enfin appelé Léa", "Appeler Léa"),
            ("j'ai pris rendez-vous chez le véto", "Prendre rendez-vous chez le véto"), ("j'ai fait les courses", "Faire les courses"), ("coche l'ampoule", "Changer l'ampoule"),
            ("j'ai fini le dm de maths", "Maths, DM chapitre 4"), ("l'anglais c'est fait", "Anglais, Fiche vocabulaire")
        ]
        for (line, name) in expected { XCTAssertEqual(title(line), name, line) }
    }

    func testDropped() {
        XCTAssertEqual(title("annule la conduite de mardi"), "Conduite, mardi 19 janvier")
        XCTAssertEqual(title("annule la conduite de jeudi"), "Conduite, jeudi 14 janvier")
        XCTAssertEqual(title("supprime le concert de Zoé"), "Concert de Zoé")
        XCTAssertEqual(title("enlève le loyer de ma liste"), "Payer le loyer")
        XCTAssertNil(title("annule la conduite de vendredi"))
    }

    func testLeavesTheRestAlone() {
        for line in ["j'ai mangé avec Léa", "j'ai bossé 4h dimanche", "j'ai fini à 21h", "j'ai vu Léa au concert", "j'ai un dm de maths", "j'ai rendu les clés ?", "j'ai payé 12 €", "annule mon taf de samedi", "j'ai perdu mes clés", "rendre les clés vendredi"] {
            XCTAssertNil(title(line), line)
        }
    }

    /// Un cours annulé, ou un prof absent.
    func testClassesThatDoNotHappen() {
        func course(_ subject: String, _ on: Int, _ hour: Int) -> CourseOccurrence {
            return CourseOccurrence(courseID: UUID(), subject: subject, start: day(on, hour), end: day(on, hour + 1), placeUID: nil, isCancelled: false)
        }
        var things: NotedThings = noted
        things.classes = [course("Maths", 13, 8), course("Anglais LV1", 14, 9), course("Maths", 14, 10), course("Philosophie", 14, 11), course("Anglais LV1", 21, 9)]
        func found(_ line: String) -> String? {
            guard case .noted(let change)? = QuickWish.read(line, categories: ["Repas"], noted: things, isRunning: false, now: now, calendar: cal) else { return nil }
            return "\(change.title(calendar: cal)) | \(change.detail(calendar: cal))"
        }
        for line in ["mon prof d'anglais est absent jeudi", "pas d'anglais jeudi", "annule anglais jeudi", "le cours d'anglais est annulé jeudi", "prof d'anglais absente"] {
            XCTAssertEqual(found(line), "Pas d'Anglais LV1, jeudi 14 janvier | Annuler 09:00 à 10:00", line)
        }
        XCTAssertEqual(found("pas de maths demain"), "Pas de Maths, mercredi 13 janvier | Annuler 08:00 à 09:00")
        XCTAssertEqual(found("j'ai pas philo jeudi"), "Pas de Philosophie, jeudi 14 janvier | Annuler 11:00 à 12:00")
        XCTAssertEqual(found("pas cours jeudi"), "Pas cours, jeudi 14 janvier | Annuler 3 cours")
        for line in ["pas de taf jeudi", "pas cours jeudi ?", "pas de devoirs de maths jeudi", "prof de maths absent hier", "pas cours samedi", "j'ai pas compris les maths", "pas de sport jeudi"] {
            XCTAssertNil(found(line), line)
        }
    }

    /// « Annule maths jeudi » ne touche jamais au taf du jour.
    func testASubjectNeverCancelsWork() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [ShiftFact(start: day(14, 14), end: day(14, 18), activity: .work)]
        XCTAssertNil(PlanChange.read("annule maths jeudi", facts: facts, now: now, calendar: cal))
        XCTAssertNotNil(PlanChange.read("annule jeudi", facts: facts, now: now, calendar: cal))
    }

    /// Dans la recherche, une chose à faire neuve reste une chose à faire.
    func testThroughTheSearch() {
        func wish(_ line: String) -> QuickWish? { return QuickWish.read(line, categories: ["Repas"], noted: noted, isRunning: false, now: now, calendar: cal) }
        guard case .noted(.done)? = wish("j'ai rendu les clés"), case .noted(.dropBigDay)? = wish("annule le concert de Zoé"), case .todo? = wish("rappelle-moi d'annuler le permis bateau"),
              case .todo? = wish("rendre les clés vendredi") else { return XCTFail("Une phrase part au mauvais endroit") }
        XCTAssertNil(NotedChange.done(noted.todos[0]).question(calendar: cal))
        XCTAssertEqual(NotedChange.dropBigDay(noted.bigDays[0]).question(calendar: cal), "J'enlève : Concert de Zoé ?")
    }

    /// « J'ai acheté le lait » coche la liste de courses, sans toucher au reste.
    func testGroceriesAreTicked() {
        noted.todos.removeAll { $0.text == "Faire les courses" }
        noted.groceries = Groceries.read("lait, 2 baguettes, pâtes") + [GroceryItem(name: "Œufs", isTaken: true)]
        XCTAssertEqual(title("j'ai acheté le lait"), "Lait")
        XCTAssertEqual(title("j'ai pris du lait et des pâtes"), "Lait, Pâtes")
        XCTAssertEqual(title("j'ai fait les courses"), "Lait, Baguettes, Pâtes")
        XCTAssertNil(title("j'ai acheté un téléphone"))
        XCTAssertNil(title("j'ai pas acheté le lait"))
        XCTAssertNil(title("j'ai acheté le lait 2 €"), "Un frais")
    }

    func testAMovedHomework() {
        let change: NotedChange? = NotedChange.read("le dm de maths est reporté à mardi", in: noted, now: now, calendar: cal)
        XCTAssertEqual(change, .moveHomework(noted.homework[0], to: day(19)))
        XCTAssertNil(NotedChange.read("le dm de maths est reporté", in: noted, now: now, calendar: cal))
        XCTAssertNil(title("le contrôle de physique est reporté à lundi"))
        let fresh: QuickWish? = QuickWish.read("le contrôle de physique est reporté à lundi", categories: [], isRunning: false, now: now, calendar: cal)
        guard case .homework(let subject, _, let due)? = fresh else { return XCTFail("\(String(describing: fresh))") }
        XCTAssertEqual(subject, "Physique")
        XCTAssertEqual(due, day(18))
    }

    func testMoneySentences() {
        func wish(_ line: String) -> QuickWish? { return QuickWish.read(line, categories: ["Repas"], isRunning: false, now: now, calendar: cal) }
        XCTAssertEqual(wish("mets 30 € dans mon épargne"), .saving(cents: 3000, goal: ""))
        XCTAssertEqual(wish("ma paie est de 512 €"), .paid(cents: 51_200))
        XCTAssertNotEqual(wish("ma paie est de 12 €"), .paid(cents: 1200))
    }
}
