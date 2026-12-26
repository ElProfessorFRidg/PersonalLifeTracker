import XCTest
@testable import PersonalLifeTracker

/// Un congé dit en une phrase. Le 6 janvier 2027 est un mercredi.
final class LeaveWishTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func read(_ text: String) -> String? {
        return LeaveWish.read(text, now: makeDate(cal, 2027, 1, 6, 15, 0), calendar: cal)?.title(calendar: cal)
    }

    func testLeaveInOneSentence() {
        XCTAssertEqual(read("congé du 10 au 15 février"), "Congé payé, du 10 au 15 février")
        XCTAssertEqual(read("Congés du 28 février au 3 mars"), "Congé payé, du 28 février au 3 mars")
        XCTAssertEqual(read("je suis en vacances la semaine prochaine"), "Congé payé, du 11 au 17 janvier")
        XCTAssertEqual(read("je pose vendredi"), "Congé payé, vendredi 8 janvier")
        XCTAssertEqual(read("congé sans solde le 1er février"), "Sans solde, lundi 1er février")
        XCTAssertEqual(read("vacances du lundi au vendredi"), "Congé payé, du 11 au 15 janvier")
        XCTAssertEqual(read("je pose jeudi et vendredi"), "Congé payé, du 7 au 8 janvier")
    }

    func testIllness() {
        XCTAssertEqual(read("je suis malade demain"), "Maladie, jeudi 7 janvier")
        XCTAssertEqual(read("en arrêt jusqu'à vendredi"), "Maladie, du 6 au 8 janvier")
        XCTAssertEqual(read("arrêt de travail de 3 jours"), "Maladie, du 6 au 8 janvier")
        XCTAssertEqual(read("malade du lundi au vendredi"), "Maladie, du 4 au 8 janvier")
        XCTAssertEqual(read("j'étais malade hier"), "Maladie, mardi 5 janvier")
        XCTAssertEqual(read("j'étais malade du 2 au 4 janvier"), "Maladie, du 2 au 4 janvier")
    }

    func testOtherSentencesAreLeftAlone() {
        for text in ["congé", "je suis malade", "congés payés", "vacances de février", "je suis en congé vendredi ?", "combien de congés en février", "arrêt de bus demain", "message malade demain",
                     "maths demain", "samedi 14h 18h", "vacances au ski le 10 février", "congé le 30 et le 12"] {
            XCTAssertNil(read(text), text)
        }
    }

    func testTheSearchActsOnEverydayWords() {
        func wish(_ text: String, isRunning: Bool = false) -> QuickWish? {
            return QuickWish.read(text, categories: ArgentExpensesData.defaultCategories, isRunning: isRunning, now: makeDate(cal, 2027, 1, 6, 15, 0), calendar: cal)
        }
        XCTAssertEqual(wish("12€ resto"), .expense(cents: 1200, category: "Repas"))
        XCTAssertEqual(wish("kebab 8€50"), .expense(cents: 850, category: "Repas"))
        XCTAssertEqual(wish("j'ai payé 14 euros d'uber"), .expense(cents: 1400, category: "Transport"))
        XCTAssertEqual(wish("j'ai eu 15€ de tips"), .tip(cents: 1500))
        XCTAssertEqual(wish("je commence le taf"), .start)
        XCTAssertEqual(wish("j'ai fini de bosser", isRunning: true), .stop)
        XCTAssertEqual(wish("permis dans 3 semaines"), .bigDay(name: "Permis", date: makeDate(cal, 2027, 1, 27, 0, 0)))
        XCTAssertEqual(wish("contrôle d'histoire mardi"), .homework(subject: "Histoire", text: "contrôle d'histoire", due: makeDate(cal, 2027, 1, 12, 0, 0)))
        guard case .leave = wish("malade demain") else { return XCTFail("malade demain") }
        for text in ["lait, œufs, pain", "j'ai plus de shampoing", "ajoute du pain à ma liste"] {
            guard case .groceries = wish(text) else { return XCTFail(text) }
        }
        for text in ["j'ai plus de temps", "maths, anglais", "samedi, dimanche", "j'ai plus de batterie"] { XCTAssertNil(wish(text), text) }
    }
}
