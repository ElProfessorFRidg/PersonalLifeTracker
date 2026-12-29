import XCTest
@testable import PersonalLifeTracker

final class TeamDayTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func member(_ name: String, _ slots: [(Date, Date)]) -> EchMember {
        var one: EchMember = EchMember(name: name)
        one.slots = slots.map { EchTeamSlot(start: $0.0, end: $0.1) }
        return one
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date { return nov17(hour, minute) }

    func testEveryoneOnTheSameAxis() throws {
        let team: [EchMember] = [member("Zoé", [(at(14), at(20))]), member("Karim", [(at(8, 30), at(13))]), member("Absent", [])]
        let day: TeamDay = try XCTUnwrap(TeamDay(team: team, mine: [ShiftFact(start: at(10), end: at(14))], on: at(9), calendar: cal))
        XCTAssertEqual(day.rows.map { $0.name }, ["Karim", "Toi", "Zoé"])
        XCTAssertEqual(day.from, at(8))
        XCTAssertEqual(day.to, at(20))
        XCTAssertEqual(day.share(at(14)), 0.5, accuracy: 0.001)
        XCTAssertEqual(day.relay(calendar: cal), ["Déjà là quand tu arrives : Karim", "Zoé prend la suite à 14:00"])
    }

    /// La feuille d'un créneau montre d'abord ceux que tu croises, le reste d'un toucher.
    func testTogetherComesFirst() throws {
        let team: [EchMember] = [member("Karim", [(at(8), at(10))]), member("Zoé", [(at(13), at(20))]), member("Paul", [(at(9), at(10, 30))])]
        let day: TeamDay = try XCTUnwrap(TeamDay(team: team, mine: [ShiftFact(start: at(10), end: at(14))], on: at(9), calendar: cal))
        XCTAssertEqual(day.together.map { $0.name }, ["Paul", "Toi", "Zoé"])
        XCTAssertEqual(day.rows.count, 4)
        // Personne ne te croise, ou un jour sans toi : tout le monde reste à l'écran.
        let early: TeamDay = try XCTUnwrap(TeamDay(team: Array(team.prefix(1)), mine: [ShiftFact(start: at(10), end: at(14))], on: at(9), calendar: cal))
        XCTAssertEqual(early.together.map { $0.name }, ["Karim", "Toi"])
        let without: TeamDay = try XCTUnwrap(TeamDay(team: team, mine: [], on: at(9), calendar: cal))
        XCTAssertEqual(without.together.count, 3)
    }

    /// Il manque l'horaire de quelqu'un : l'app ne dit pas que tu fermes.
    func testNoClosingWhenSomeoneIsMissing() throws {
        let two: [EchMember] = [member("Zoé", [(at(12), at(15))]), member("Karim", [(at(12), at(14))])]
        let day: TeamDay = try XCTUnwrap(TeamDay(team: two, mine: [ShiftFact(start: at(12), end: at(16))], on: at(9), calendar: cal))
        XCTAssertEqual(day.relay(isSure: false, calendar: cal), [])
        XCTAssertEqual(day.relay(calendar: cal), ["Tu fermes"])
    }

    func testStillThereOrClosing() throws {
        let mine: [ShiftFact] = [ShiftFact(start: at(12), end: at(16))]
        let long: TeamDay = try XCTUnwrap(TeamDay(team: [member("Zoé", [(at(13), at(20, 15))])], mine: mine, on: at(9), calendar: cal))
        XCTAssertEqual(long.relay(calendar: cal), ["Encore là quand tu pars : Zoé"])
        XCTAssertEqual(long.to, at(21))
        let short: TeamDay = try XCTUnwrap(TeamDay(team: [member("Zoé", [(at(10), at(15))])], mine: mine, on: at(9), calendar: cal))
        XCTAssertEqual(short.relay(calendar: cal), ["Déjà là quand tu arrives : Zoé"])
        let two: [EchMember] = [member("Zoé", [(at(12), at(15))]), member("Karim", [(at(12), at(14))])]
        XCTAssertEqual(TeamDay(team: two, mine: mine, on: at(9), calendar: cal)?.relay(calendar: cal), ["Tu fermes"])
    }

    func testDaysWithoutYouStillShow() throws {
        let team: [EchMember] = [member("Zoé", [(at(14), at(20)), (nov16(9, 0), nov16(12, 0))])]
        XCTAssertEqual(TeamDay.days(team: team, from: at(9), calendar: cal), [cal.startOfDay(for: at(9))])
        let day: TeamDay = try XCTUnwrap(TeamDay(team: team, mine: [], on: at(9), calendar: cal))
        XCTAssertEqual(day.relay(calendar: cal), [])
        XCTAssertNil(TeamDay(team: team, mine: [], on: nov16(9, 0).addingTimeInterval(-86_400), calendar: cal))
    }
}
