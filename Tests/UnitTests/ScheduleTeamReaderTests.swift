import XCTest
@testable import PersonalLifeTracker

/// Les collègues d'un planning d'équipe. Prénoms inventés.
final class ScheduleTeamReaderTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris

    private func at(_ day: Int, _ hour: Int) -> Date { return makeDate(cal, 2026, 12, day, hour, 0) }

    private func mates(_ csv: String, _ names: [String] = ["Lina"]) -> [ScheduleTeamReader.Mate] {
        let options: ScheduleParseOptions = ScheduleParseOptions(names: names, referenceDate: at(23, 7), calendar: cal)
        let lines: [OCRTextLine] = SpreadsheetPlanning.lines(SpreadsheetSheet(csv: csv), now: Date(), calendar: TestCalendar.utc)
        let mine: ScheduleParseResult = ScheduleReader.read(lines: lines, options: options)
        return ScheduleTeamReader.mates(lines: lines, options: options, rowNames: mine.rowNames, mine: mine.chosenRowIndex)
    }

    private let sheet: String = """
    ;Lundi 28/12;Mardi 29/12;Mercredi 30/12
    Lina;9h-13h;Repos;14h-20h
    Karim;Repos;9h-13h;9h-17h
    Zoé;14h-20h;14h-20h;
    """

    func testEveryOtherRowIsRead() {
        let list: [ScheduleTeamReader.Mate] = mates(sheet)
        XCTAssertEqual(list.map { $0.name }, ["Karim", "Zoé"])
        XCTAssertEqual(list.first?.slots, [EchTeamSlot(start: at(29, 9), end: at(29, 13)), EchTeamSlot(start: at(30, 9), end: at(30, 17))])
        XCTAssertEqual(list.map { $0.weeks }, [[at(28, 0)], [at(28, 0)]])
    }

    func testWhoWorksWithYou() {
        let team: [EchMember] = ScheduleTeamReader.merging([], mates: mates(sheet), calendar: cal)
        XCTAssertEqual(EchTeamRules.present(team, start: at(30, 14), end: at(30, 20)), ["Karim"])
        XCTAssertEqual(EchTeamRules.present(team, start: at(28, 9), end: at(28, 13)), [])
        XCTAssertEqual(EchTeamRules.free(team, on: at(28, 0), calendar: cal), ["Karim"])
    }

    func testANewPlanningReplacesTheWeek() {
        let first: [EchMember] = ScheduleTeamReader.merging([], mates: mates(sheet), calendar: cal)
        let changed: String = sheet.replacingOccurrences(of: "9h-13h;9h-17h", with: "9h-13h;Repos")
        let team: [EchMember] = ScheduleTeamReader.merging(first, mates: mates(changed), calendar: cal)
        XCTAssertEqual(team.count, 2)
        XCTAssertEqual(EchTeamRules.present(team, start: at(30, 14), end: at(30, 20)), [])
    }

    /// Tant que ta ligne n'est pas connue, personne n'est rangé parmi tes collègues.
    func testNothingWithoutYourRow() {
        XCTAssertEqual(mates(sheet, ["Nadia"]), [])
    }

    func testAnUnreadableCellIsNotADayOff() {
        let team: [EchMember] = ScheduleTeamReader.merging([], mates: [
            ScheduleTeamReader.Mate(name: "Karim", slots: [EchTeamSlot(start: at(29, 9), end: at(29, 13))], weeks: [at(28, 0)], isComplete: false)
        ], calendar: cal)
        XCTAssertEqual(EchTeamRules.free(team, on: at(30, 0), calendar: cal), [])
        XCTAssertEqual(EchTeamRules.present(team, start: at(29, 9), end: at(29, 12)), ["Karim"])
    }

    func testShortNames() {
        XCTAssertEqual(ScheduleTeamReader.shortName("DURAND Zoé"), "Zoé D.")
        XCTAssertEqual(ScheduleTeamReader.shortName("KARIM"), "Karim")
        XCTAssertEqual(ScheduleTeamReader.shortName("Jean Marc LE GOFF"), "Jean Marc L.")
        XCTAssertEqual(ScheduleTeamReader.shortName("AB"), "AB")
    }
}
