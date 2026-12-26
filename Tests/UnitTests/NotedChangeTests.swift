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

    /// Dans la recherche, une chose à faire neuve reste une chose à faire.
    func testThroughTheSearch() {
        func wish(_ line: String) -> QuickWish? { return QuickWish.read(line, categories: ["Repas"], noted: noted, isRunning: false, now: now, calendar: cal) }
        guard case .noted(.done)? = wish("j'ai rendu les clés"), case .noted(.dropBigDay)? = wish("annule le concert de Zoé"), case .todo? = wish("rappelle-moi d'annuler le permis bateau"),
              case .todo? = wish("rendre les clés vendredi") else { return XCTFail("Une phrase part au mauvais endroit") }
        XCTAssertNil(NotedChange.done(noted.todos[0]).question(calendar: cal))
        XCTAssertEqual(NotedChange.dropBigDay(noted.bigDays[0]).question(calendar: cal), "J'enlève : Concert de Zoé ?")
    }
}
