import XCTest
@testable import PersonalLifeTracker

/// L'écran d'import nourri par une feuille de calcul : codes à expliquer une fois, liste d'équipe où il faut dire qui tu es.
@MainActor
final class PlanningImportSheetTests: XCTestCase {
    private var savedCodes: Any?

    override func setUp() async throws {
        savedCodes = UserDefaults.standard.object(forKey: ShiftCodes.defaultsKey)
        UserDefaults.standard.removeObject(forKey: ShiftCodes.defaultsKey)
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(savedCodes, forKey: ShiftCodes.defaultsKey)
    }

    func testOneAnswerFillsEveryDayWithTheSameCode() throws {
        let model = PlanningImportModel()
        model.start(sheet: SpreadsheetSheet(csv: ";Lundi 04/01/2027;Mardi 05/01/2027;Mercredi 06/01/2027\nLina;M;S;M\nTom;S;M;M"), names: ["Lina"])
        XCTAssertEqual(model.drafts.map { $0.code }, ["M", "S", "M"])
        XCTAssertFalse(model.canKeep)
        XCTAssertNil(model.applyEdit(id: try XCTUnwrap(model.drafts.first).id, startText: "6h", endText: "14h"))
        XCTAssertEqual(model.drafts.map { $0.startMinutes }, [360, nil, 360])
        XCTAssertNil(model.applyEdit(id: model.drafts[1].id, startText: "22h", endText: "6h"))
        XCTAssertEqual(model.drafts.map { $0.endMinutes }, [840, 1800, 840])
        XCTAssertTrue(model.canKeep)
    }

    func testTeamListAsksWhoYouAre() {
        let model = PlanningImportModel()
        model.start(sheet: SpreadsheetSheet(csv: "Nom;Date;Début;Fin\nLina;04/01/2027;9h;12h\nTom;04/01/2027;12h;18h"), names: [])
        XCTAssertTrue(model.needsPerson)
        XCTAssertEqual(model.messagePeople, ["Lina", "Tom"])
        model.choosePerson("Tom")
        XCTAssertFalse(model.needsPerson)
        XCTAssertEqual(model.drafts.map { $0.startMinutes }, [720])
        XCTAssertEqual(model.learnedProfile, "Tom")
    }

    func testSheetWithoutPlanningSaysSo() {
        let model = PlanningImportModel()
        model.start(sheet: SpreadsheetSheet(csv: "Budget;120\nCourses;45"), names: ["Lina"])
        guard case .failed(let title, _) = model.phase else { return XCTFail("échec attendu") }
        XCTAssertEqual(title, "Aucun planning dans cette feuille")
    }
}
