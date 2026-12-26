import XCTest
@testable import PersonalLifeTracker

/// Le récap d'un contrat entier. Une saison du lundi 15 juin au dimanche 30 août 2026.
final class RetroJobTests: XCTestCase {
    private let cal: Calendar = TestCalendar.utc

    private func at(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date { return makeDate(cal, 2026, month, day, hour, minute) }
    private func plain(_ text: String?) -> String? { return text?.replacingOccurrences(of: "\u{00A0}", with: " ") }

    private var season: ContractFact { return RetroSample.season(cal) }
    private var facts: AppFacts {
        var f: AppFacts = RetroSample.facts(cal)
        f.contracts = [season]
        return f
    }

    private func known(until now: Date) -> AppFacts {
        var f: AppFacts = facts
        f.sessions = f.sessions.filter { ($0.end ?? $0.start) <= min(now, at(8, 31)) }
        return f
    }

    func testItTellsTheWholeContractAndOnlyThat() throws {
        let retro: Retro = try XCTUnwrap(RetroSample.job(cal))
        XCTAssertEqual(retro.title, "Ta saison")
        XCTAssertEqual(retro.againTitle, "Revoir ta saison")
        XCTAssertEqual(retro.theme, .valise)
        XCTAssertTrue(plain(retro.pages[0].text)?.hasPrefix("Du 15 juin au 30 août, ") == true, retro.pages[0].text)
        XCTAssertEqual(retro.pages.last?.kicker, "Bien joué. Saison bouclée.")
        XCTAssertEqual(plain(retro.jar.caption), "de taf en 11 semaines")
        // Des cours en juin : ils ne sont pas du contrat.
        XCTAssertFalse(retro.pages.contains(where: { $0.id == "partage" || $0.id == "duo" }))
        let weeks: RetroPage = try XCTUnwrap(retro.pages.first(where: { $0.id == "mois" }))
        XCTAssertEqual(weeks.axis.count, 11)
        XCTAssertTrue(plain(weeks.kicker)?.hasPrefix("Semaine du ") == true, weeks.kicker)
    }

    func testALongContractGoesMonthByMonth() throws {
        let long: ContractFact = ContractFact(kind: .cdd, start: at(1, 5), end: at(9, 30))
        let retro: Retro = try XCTUnwrap(RetroRules.make(contract: long, facts: facts, gross: nil, now: at(10, 1, 9), calendar: cal))
        XCTAssertEqual(retro.title, "Ton CDD")
        XCTAssertEqual(retro.pages.first(where: { $0.id == "mois" })?.axis, ["J", "F", "M", "A", "M", "J", "J", "A", "S"])
        XCTAssertEqual(plain(retro.jar.caption), "de taf en 9 mois")
    }

    /// Le dernier soir, puis quatre jours. Pas avant, pas après, pas si le contrat est renouvelé.
    func testItComesWithTheLastShift() {
        func offered(_ now: Date, _ change: (inout AppFacts) -> Void = { _ in }) -> RetroKind? {
            var f: AppFacts = known(until: now)
            change(&f)
            return RetroRules.offer(facts: f, opened: [], hidden: [], now: now, calendar: cal)?.retro.kind
        }
        XCTAssertNotEqual(offered(at(8, 26, 12)), .job)
        XCTAssertEqual(offered(at(8, 30, 22, 30)), .job)
        XCTAssertEqual(offered(at(9, 3, 9)), .job)
        XCTAssertNotEqual(offered(at(9, 5, 9)), .job)
        XCTAssertNotEqual(offered(at(8, 30, 19)) { $0.shifts = [ShiftFact(start: self.at(8, 30, 18), end: self.at(8, 30, 23))] }, .job)
        XCTAssertNotEqual(offered(at(9, 1, 9)) { $0.contracts.append(ContractFact(kind: .cdi, start: self.at(8, 31))) }, .job)
    }

    /// Déjà vu : une semaine toute neuve passe devant.
    func testOnceOpenedItLeavesRoom() throws {
        let now: Date = at(8, 31, 9)
        let id: String = try XCTUnwrap(RetroSample.job(cal)).id
        let next: RetroOffer = try XCTUnwrap(RetroRules.offer(facts: known(until: now), opened: [id], hidden: [], now: now, calendar: cal))
        XCTAssertEqual(next.retro.kind, .week)
        XCTAssertFalse(next.isOpened)
        XCTAssertNotEqual(RetroRules.offer(facts: known(until: now), opened: [], hidden: [id], now: now, calendar: cal)?.retro.kind, .job)
    }

    func testTwoJobsStayApart() throws {
        let bar: UUID = UUID()
        let shop: UUID = UUID()
        let summer: ContractFact = ContractFact(kind: .cdd, start: at(6, 1), end: at(6, 30), employerID: UUID(), placeIDs: [bar])
        let other: ContractFact = ContractFact(kind: .cdi, start: at(1, 1), employerID: UUID(), placeIDs: [shop])
        var f: AppFacts = AppFacts(contracts: [summer, other], base: .exact)
        for day in [2, 9, 16, 23] {
            f.sessions.append(SessionFact(start: at(6, day, 18), end: at(6, day, 22), placeID: bar))
            f.sessions.append(SessionFact(start: at(6, day + 1, 9), end: at(6, day + 1, 17), placeID: shop))
        }
        let retro: Retro = try XCTUnwrap(RetroRules.make(contract: summer, facts: f, gross: nil, now: at(7, 1, 9), calendar: cal))
        XCTAssertEqual(plain(retro.jar.value), "16 h")
        XCTAssertEqual(RetroJob.finished(in: FactPeriods.year(at(7, 1), calendar: cal), facts: f, now: at(7, 1, 9), calendar: cal).map { $0.id }, [summer.id])
    }

    func testTheReminderWaitsForTheLastShift() {
        var f: AppFacts = known(until: at(8, 24))
        XCTAssertEqual(RetroJob.reminder(f, now: at(8, 24, 9), calendar: cal)?.date, at(8, 30, 18))
        f.shifts = [ShiftFact(start: at(8, 30, 18), end: at(8, 30, 23))]
        let late: ModuleReminder? = RetroJob.reminder(f, now: at(8, 24, 9), calendar: cal)
        XCTAssertEqual(late?.date, at(8, 31, 11))
        XCTAssertEqual(late?.title, "Ta saison en chiffres")
        XCTAssertTrue(plain(late?.body)?.hasSuffix("h de taf en 11 semaines. Ta valise est prête.") == true, late?.body ?? "")
    }

    func testSpans() {
        func span(_ days: Int) -> String? { return plain(RetroJob.span(DateInterval(start: at(1, 1), end: at(1, 1).addingTimeInterval(Double(days) * 86_400)), calendar: cal)) }
        XCTAssertEqual([1, 9, 28, 77, 183, 400, 900].map { span($0) }, ["1 jour", "9 jours", "4 semaines", "11 semaines", "6 mois", "13 mois", "2 ans"])
    }
}
