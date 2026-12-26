import XCTest
@testable import PersonalLifeTracker

final class FieldHintsTests: XCTestCase {
    func testMostUsedComesFirstThenTheLatest() {
        XCTAssertEqual(FieldHints.list(typed: "", known: ["Inès", "Tom", "tom ", "Zoé"], common: ["Tom", "Autre"]), ["Tom", "Inès", "Zoé", "Autre"])
    }

    func testTypingFiltersWithoutAccentsAndInsideWords() {
        let known: [String] = ["Mathématiques", "Physique", "Sciences de l'ingénieur", "Enseignement physique"]
        XCTAssertEqual(FieldHints.list(typed: "math", known: known), ["Mathématiques"])
        XCTAssertEqual(FieldHints.list(typed: "PHY", known: known), ["Physique", "Enseignement physique"])
        XCTAssertEqual(FieldHints.list(typed: "xyz", known: known), [])
    }

    func testAChosenAnswerKeepsTheOthersAtHand() {
        XCTAssertEqual(FieldHints.list(typed: "Tom", known: ["Tom", "Inès"]), ["Tom", "Inès"])
        XCTAssertTrue(FieldHints.isSame(" inès", "Ines"))
    }

    func testLongOrEmptyAnswersAreLeftOut() {
        let long: String = String(repeating: "a", count: 40)
        XCTAssertEqual(FieldHints.list(typed: "", known: ["", "  ", long, "a\nb", "Ok"]), ["Ok"])
        XCTAssertEqual(FieldHints.list(typed: "", known: (1...20).map { "Nom \($0)" }).count, FieldHints.limit)
    }

    func testTagsCompleteTheLastWord() {
        let known: [String] = ["boulot", "fac", "Boum"]
        XCTAssertEqual(FieldHints.tags(typed: "", known: known), ["boulot", "fac", "Boum"])
        XCTAssertEqual(FieldHints.tags(typed: "fac, bo", known: known), ["boulot", "Boum"])
        XCTAssertEqual(FieldHints.tags(typed: "fac, ", known: known), ["boulot", "Boum"])
        XCTAssertEqual(FieldHints.adding("boulot", to: "fac, bo"), "fac, boulot, ")
        XCTAssertEqual(FieldHints.adding("fac", to: ""), "fac, ")
    }
}
