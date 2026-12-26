import XCTest
@testable import PersonalLifeTracker

final class JobPerksTests: XCTestCase {

    private let cal: Calendar = TestCalendar.paris

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { return makeDate(cal, y, m, d, 0, 0) }

    private func contract(_ kind: ContractKind = .cdi, start: Date, end: Date? = nil, hours: Double, employer: UUID? = nil) -> ContractFact {
        return ContractFact(kind: kind, start: start, end: end, weeklyHours: hours, hourlyGross: 12.51, employerID: employer)
    }

    private func list(_ one: ContractFact, sessions: [SessionFact] = [], birth: Date? = nil, nets: [Int] = [], now: Date) -> [JobPerkKind: JobPerk] {
        var facts: AppFacts = AppFacts()
        facts.contracts = [one]
        facts.sessions = sessions
        let found: [JobPerk] = JobPerks.list(contract: one, facts: facts, birth: birth, nets: nets, now: now, calendar: cal)
        return Dictionary(uniqueKeysWithValues: found.map { ($0.kind, $0) })
    }

    /// Les exemples de service-public et de Mon Compte Formation : 7 h donnent 100 €, le mi-temps donne tout.
    func testTrainingMoneyFollowsTheOfficialExamples() {
        let year: DateInterval = FactPeriods.year(day(2027, 6, 1), calendar: cal)
        func cents(_ hours: Double, from start: Date, to end: Date? = nil) -> Int {
            return JobPerks.trainingCents(contracts: [contract(start: start, end: end, hours: hours)], year: year, calendar: cal)
        }
        XCTAssertEqual(cents(7, from: day(2026, 9, 1)), 10_000)
        XCTAssertEqual(cents(17.5, from: day(2026, 9, 1)), 50_000)
        XCTAssertEqual(cents(35, from: day(2026, 9, 1)), 50_000)
        XCTAssertEqual(cents(15, from: day(2026, 9, 1)), 21_429)
        XCTAssertEqual(cents(0, from: day(2026, 9, 1)), 0)
        XCTAssertEqual(cents(10, from: day(2028, 1, 1)), 0)
        // Deux petits jobs s'additionnent.
        let two: [ContractFact] = [contract(start: day(2026, 1, 1), hours: 9), contract(start: day(2026, 1, 1), hours: 9)]
        XCTAssertEqual(JobPerks.trainingCents(contracts: two, year: year, calendar: cal), 50_000)
        XCTAssertEqual(JobPerks.trainingCents(contracts: [contract(.stage, start: day(2026, 1, 1), hours: 35)], year: year, calendar: cal), 0)
    }

    /// Le seuil publié au 1er décembre 2026, puis celui de juin.
    func testTheBonusFloorFollowsTheMinimumWage() {
        XCTAssertEqual(JobPerks.bonusFloorCents(on: day(2026, 12, 26), calendar: cal), 116_280)
        let one: ContractFact = contract(start: day(2026, 1, 5), hours: 30)
        XCTAssertEqual(list(one, nets: [120_000, 118_000, 121_000], now: day(2026, 12, 26))[.bonus]?.isOpen, true)
        XCTAssertEqual(list(one, nets: [120_000, 50_000, 121_000], now: day(2026, 12, 26))[.bonus]?.isOpen, false)
        XCTAssertEqual(list(one, nets: [120_000, 121_000], now: day(2026, 12, 26))[.bonus]?.isOpen, false)
        XCTAssertEqual(list(one, now: day(2026, 12, 26))[.bonus]?.value, "Dès 1\u{202F}162,80\u{00A0}€ net par mois")
        XCTAssertEqual(list(one, birth: day(2009, 5, 1), nets: [200_000, 200_000, 200_000], now: day(2026, 12, 26))[.bonus]?.value, "Dès 18 ans")
    }

    func testTheLastCheckupDayIsSaid() {
        let one: ContractFact = contract(.cdi, start: day(2026, 9, 26), hours: 12)
        XCTAssertEqual(list(one, now: day(2026, 12, 25))[.checkup]?.value.hasPrefix("Avant le "), true)
        XCTAssertEqual(list(one, now: day(2026, 12, 26))[.checkup]?.value, "Dernier jour aujourd'hui")
        XCTAssertEqual(list(one, now: day(2026, 12, 27))[.checkup]?.value.hasPrefix("Elle était à faire"), true)
    }

    /// Trois mois, deux en alternance, avant le premier jour quand on est mineur. Un renouvellement ne remet rien à zéro.
    func testTheCheckupDate() {
        let employer: UUID = UUID()
        let first: ContractFact = contract(.cdd, start: day(2026, 9, 7), end: day(2026, 11, 30), hours: 12, employer: employer)
        let next: ContractFact = contract(.cdd, start: day(2026, 12, 1), end: day(2027, 3, 31), hours: 12, employer: employer)
        XCTAssertEqual(JobPerks.checkupLimit(next, contracts: [first, next], birth: nil, calendar: cal), day(2026, 12, 7))
        XCTAssertEqual(JobPerks.checkupLimit(first, contracts: [first], birth: day(2009, 1, 1), calendar: cal), day(2026, 9, 7))
        let learner: ContractFact = contract(.apprentissage, start: day(2026, 9, 1), hours: 35)
        XCTAssertEqual(JobPerks.checkupLimit(learner, contracts: [learner], birth: day(2005, 1, 1), calendar: cal), day(2026, 11, 1))
    }

    func testStudyDaysNeedSixtyWorkedDays() {
        let one: ContractFact = contract(start: day(2026, 1, 5), hours: 12)
        func worked(_ count: Int) -> [SessionFact] {
            return (0..<count).map { (i: Int) -> SessionFact in
                let start: Date = makeDate(cal, 2026, 2, 1 + i, 9, 0)
                return SessionFact(activity: .work, start: start, end: start.addingTimeInterval(14_400))
            }
        }
        XCTAssertEqual(list(one, sessions: worked(59), now: day(2026, 12, 26))[.studyLeave]?.value, "Encore 1 jour de taf")
        XCTAssertEqual(list(one, sessions: worked(60), now: day(2026, 12, 26))[.studyLeave]?.isOpen, true)
        let learner: ContractFact = contract(.apprentissage, start: day(2026, 9, 1), hours: 35)
        XCTAssertEqual(list(learner, now: day(2026, 12, 26))[.studyLeave]?.value, "5 jours payés")
    }

    /// Un stage n'est pas un contrat de travail. La mutuelle, c'est à l'arrivée.
    func testWhoAndWhen() {
        XCTAssertTrue(list(contract(.stage, start: day(2026, 12, 1), hours: 35), now: day(2026, 12, 26)).isEmpty)
        let small: ContractFact = contract(start: day(2026, 12, 14), hours: 13)
        XCTAssertEqual(list(small, now: day(2026, 12, 26))[.health]?.isOpen, true)
        XCTAssertTrue(JobPerks.isSmall(small, calendar: cal))
        XCTAssertFalse(JobPerks.isSmall(contract(start: day(2026, 12, 14), hours: 20), calendar: cal))
        XCTAssertTrue(JobPerks.isSmall(contract(.cdd, start: day(2026, 12, 14), end: day(2027, 2, 28), hours: 35), calendar: cal))
        XCTAssertFalse(JobPerks.isSmall(contract(.cdd, start: day(2026, 12, 14), end: day(2027, 5, 31), hours: 35), calendar: cal))
        XCTAssertEqual(list(contract(start: day(2026, 5, 14), hours: 13), now: day(2026, 12, 26))[.health]?.isOpen, false)
    }

    func testTheMessages() {
        let one: ContractFact = contract(start: day(2026, 12, 14), hours: 13)
        let polite: String? = JobPerks.message(.health, contract: one, formal: true, name: "Camille", calendar: cal)
        XCTAssertEqual(polite, "Bonjour,\nJ'ai déjà une mutuelle. Pourriez-vous m'envoyer le formulaire de dispense pour celle de l'entreprise, et me dire si j'ai droit au versement santé ? Merci d'avance.\nCamille")
        XCTAssertEqual(JobPerks.message(.checkup, contract: one, formal: false, name: "Camille", calendar: cal)?.hasPrefix("Salut,\n"), true)
        XCTAssertNil(JobPerks.message(.training, contract: one, formal: true, name: "", calendar: cal))
    }

    /// Une seule proposition à la fois, et plus rien une fois réglé.
    func testTheNudgeComesAtTheRightTimeThenStops() {
        let one: ContractFact = contract(start: day(2026, 9, 7), hours: 13)
        var facts: AppFacts = AppFacts()
        facts.contracts = [one]
        func said(_ now: Date, _ data: JobPerksData = JobPerksData()) -> String? { return JobPerks.nudge(facts, data: data, birth: nil, now: now, calendar: cal)?.title }
        XCTAssertEqual(said(day(2026, 9, 8)), "T'as déjà une mutuelle ?")
        XCTAssertNil(said(day(2026, 10, 20)))
        XCTAssertEqual(said(day(2026, 12, 12)), "Ta visite médicale, c'est fait ?")
        XCTAssertNil(said(day(2027, 9, 1)))
        var data: JobPerksData = JobPerksData()
        data.toggle(.checkup, contract: one.id)
        XCTAssertNil(said(day(2026, 12, 12), data))
        data.toggle(.checkup, contract: one.id)
        XCTAssertEqual(data, JobPerksData())
    }
}
