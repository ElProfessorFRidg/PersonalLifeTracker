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

    /// Deux créneaux tapés dans la recherche s'ajoutent. Le même texte collé comme planning remplace la semaine.
    func testTypedSlotsNeverRemoveTheRestOfTheWeek() throws {
        let calendar: Calendar = PlanningSupport.calendar
        let monday: Date = PlanningRules.weekStart(for: Date().addingTimeInterval(14 * 86_400), calendar: calendar)
        let days: [Date] = (0..<5).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
        let text: String = [days[0], days[1]].map { (day: Date) -> String in
            let c: DateComponents = calendar.dateComponents([.day, .month, .year], from: day)
            return "\(c.day ?? 1)/\(c.month ?? 1)/\(c.year ?? 2027) 14h-18h"
        }.joined(separator: "\n")
        let friday: Date = days[4].addingTimeInterval(9 * 3600)
        let already = PlannedShift(start: friday, end: friday.addingTimeInterval(4 * 3600), activity: .work, source: "photo")
        let model = PlanningImportModel()
        model.readMessage(text, week: monday, guessesWeek: true, names: [], isTyped: true)
        XCTAssertEqual(model.drafts.count, 2)
        XCTAssertTrue(model.replacements([already]).isEmpty)
        model.readMessage(text, week: monday, guessesWeek: true, names: [])
        XCTAssertEqual(model.replacements([already]).map { $0.old.id }, [already.uid])
    }

    /// Deux jobs : le planning de l'un laisse les créneaux de l'autre, et rien ne s'enregistre tant qu'on ne sait pas à qui il est.
    func testAnImportNeverTouchesTheOtherJob() throws {
        let monday: Date = PlanningRules.weekStart(for: Date().addingTimeInterval(14 * 86_400), calendar: Calendar.current)
        let text: String = [0, 1, 2].map { (offset: Int) -> String in
            let day: Date = Calendar.current.date(byAdding: .day, value: offset, to: monday) ?? monday
            let c: DateComponents = Calendar.current.dateComponents([.day, .month, .year], from: day)
            return "\(c.day ?? 1)/\(c.month ?? 1)/\(c.year ?? 2027) 14h-18h"
        }.joined(separator: "\n")
        let shop: PlanningJob = PlanningJob(id: UUID(), name: "Monop", words: ["monop"], places: [UUID()], known: [])
        let bakery: PlanningJob = PlanningJob(id: UUID(), name: "Boulangerie", words: ["boulangerie"], places: [UUID()], known: [])
        let friday: Date = (Calendar.current.date(byAdding: .day, value: 4, to: monday) ?? monday).addingTimeInterval(7 * 3600)
        let other = PlannedShift(start: friday, end: friday.addingTimeInterval(5 * 3600), activity: .work, placeUID: bakery.places.first, employerUID: bakery.id, source: "photo")
        let model = PlanningImportModel()
        model.readMessage(text, week: monday, guessesWeek: true, names: [])
        XCTAssertEqual(model.replacements([other]).count, 1, "Un seul job : un planning refait remplace la semaine")
        model.jobs = [shop, bakery]
        XCTAssertTrue(model.needsJob)
        XCTAssertFalse(model.canKeep)
        model.chooseJob(shop.id)
        XCTAssertTrue(model.replacements([other]).isEmpty)
        XCTAssertTrue(model.canKeep)
        model.chooseJob(bakery.id)
        XCTAssertEqual(model.replacements([other]).map { $0.old.id }, [other.uid])
    }
}
