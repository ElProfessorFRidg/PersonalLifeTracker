import XCTest
@testable import PersonalLifeTracker

/// Un contact, un collègue ou une candidature dits en une phrase.
final class PersonWishTests: XCTestCase {
    func testContacts() {
        XCTAssertEqual(PersonWish.read("Mon chef s'appelle Karim"), .contact(name: "Karim", phone: "", role: "Responsable"))
        XCTAssertEqual(PersonWish.read("ma manager s’appelle léa"), .contact(name: "Léa", phone: "", role: "Responsable"))
        XCTAssertEqual(PersonWish.read("Ma collègue c'est Inès Martin, 0612345678"), .contact(name: "Inès Martin", phone: "06 12 34 56 78", role: "Collègue"))
        XCTAssertEqual(PersonWish.read("Le numéro de mon chef c'est 06.12.34.56.78"), .contact(name: "", phone: "06 12 34 56 78", role: "Responsable"))
        XCTAssertEqual(PersonWish.read("Numéro de Karim : +33 6 12 34 56 78"), .contact(name: "Karim", phone: "06 12 34 56 78", role: "Collègue"))
        XCTAssertEqual(PersonWish.read("Karim 06 12 34 56 78"), .contact(name: "Karim", phone: "06 12 34 56 78", role: "Collègue"))
        XCTAssertEqual(PersonWish.read("le tel du taf 0123456789"), .contact(name: "Le taf", phone: "01 23 45 67 89", role: "Autre"))
        for line in ["Mon chef s'appelle comment", "Mon chef est malade", "mon chef est pas là", "Mon chef est Samedi", "le numéro de mon chef ?", "Karim 12h 18h", "mon chef veut que je vienne"] {
            XCTAssertNil(PersonWish.read(line), line)
        }
    }

    func testTeammatesAndApplications() {
        XCTAssertEqual(PersonWish.read("ajoute Tom à l'équipe"), .teammate("Tom"))
        XCTAssertEqual(PersonWish.read("Léa bosse avec moi"), .teammate("Léa"))
        XCTAssertEqual(PersonWish.read("Sofiane est mon nouveau collègue"), .teammate("Sofiane"))
        XCTAssertNil(PersonWish.read("Léa bosse avec moi samedi"))
        XCTAssertNil(PersonWish.read("qui bosse avec moi"))
        XCTAssertEqual(PersonWish.read("J'ai postulé chez Fnac"), .applied("Fnac", daysAgo: 0))
        XCTAssertEqual(PersonWish.read("j'ai postulé à la boulangerie hier"), .applied("Boulangerie", daysAgo: 1))
        XCTAssertEqual(PersonWish.read("CV déposé chez zara"), .applied("Zara", daysAgo: 0))
        for line in ["j'ai postulé", "candidature spontanée", "j'ai postulé à un job", "j'ai envoyé mon cv", "candidature envoyée"] { XCTAssertNil(PersonWish.read(line), line) }
    }

    func testAContactIsNeverDoubled() {
        let first: [CTContact] = PersonWish.adding([], name: "", phone: "06 12 34 56 78", role: "Responsable", employerID: nil)
        XCTAssertEqual(first.map { $0.name }, ["Responsable"])
        let named: [CTContact] = PersonWish.adding(first, name: "Karim", phone: "", role: "Responsable", employerID: nil)
        XCTAssertEqual(named.map { "\($0.name) \($0.phone)" }, ["Karim 06 12 34 56 78"])
        let moved: [CTContact] = PersonWish.adding(named, name: "karim", phone: "07 00 00 00 00", role: "Collègue", employerID: nil)
        XCTAssertEqual(moved.count, 1)
        XCTAssertEqual(PersonWish.adding(named, name: "Léa", phone: "", role: "Responsable", employerID: nil).count, 2)
    }

    func testTheSearchReadsThem() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        func read(_ line: String) -> QuickWish? { return QuickWish.read(line, categories: ["Repas", "Parking"], isRunning: false, now: now, calendar: cal) }
        XCTAssertEqual(read("mon chef s'appelle Karim"), .person(.contact(name: "Karim", phone: "", role: "Responsable")))
        XCTAssertEqual(read("j'ai payé 12€ de parking"), .expense(cents: 1200, category: "Parking"))
    }

    func testNoteThatKeepsItsMeaning() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        func read(_ line: String) -> AskReading { return AskReading.read(line, facts: AppFacts(), categories: [], subjects: [], now: now, calendar: cal) }
        XCTAssertEqual(read("note que Karim me doit 2h"), .wish(.memo("Karim me doit 2h")))
        XCTAssertEqual(read("retiens que la clé est sous le comptoir"), .wish(.memo("La clé est sous le comptoir")))
        guard case .wish(.grades(let grades)) = read("note que j'ai eu 12 en maths") else { return XCTFail("une note se note") }
        XCTAssertEqual(grades.map { $0.value }, [1200])
        guard case .correction = read("note que j'ai bossé hier de 14h à 18h") else { return XCTFail("une correction reste une correction") }
    }

    func testAPauseSaidAfterwards() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 13, 20, 0)
        var facts: AppFacts = AppFacts()
        facts.sessions = [SessionFact(activity: .work, start: makeDate(cal, 2027, 1, 12, 9, 0), end: makeDate(cal, 2027, 1, 12, 17, 0))]
        func minutes(_ line: String) -> Int? {
            guard case .change(let change) = VoiceRules.parse(line, facts: facts, now: now, calendar: cal) else { return nil }
            let said: String = change.summary
            return ["45 min": 45, "30 min": 30].first { said.contains($0.key) || said.contains($0.key.replacingOccurrences(of: " ", with: "\u{00A0}")) }?.value
        }
        XCTAssertEqual(minutes("ma pause a duré 45 min hier"), 45)
        XCTAssertEqual(minutes("ma pause d'hier a duré 45 min"), 45)
        XCTAssertTrue(AskReading.isTold("ma pause a duré 1h"))
        XCTAssertEqual(minutes("j'ai pris 2 pauses de 15 min hier"), 30)
    }

    func testTheLastDayEndsAFixedContract() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        let short: ContractFact = ContractFact(kind: .cdd, start: makeDate(cal, 2026, 12, 1, 0, 0), end: nil, weeklyHours: 25, hourlyGross: 12)
        XCTAssertEqual(JobSaying.contractEnd("mon dernier jour est le 28 février", contract: short, now: now, calendar: cal), makeDate(cal, 2027, 2, 28, 0, 0))
        XCTAssertEqual(JobSaying.contractEnd("mon dernier jour de taf c'est le 5 mars", contract: short, now: now, calendar: cal), makeDate(cal, 2027, 3, 5, 0, 0))
        XCTAssertNil(JobSaying.contractEnd("mon dernier jour c'est quand", contract: short, now: now, calendar: cal))
    }

    func testAWholeWeekEndOff() {
        let cal: Calendar = TestCalendar.paris
        let now: Date = makeDate(cal, 2027, 1, 13, 11, 0)
        let leave: LeaveWish? = LeaveWish.read("Week-end off", now: now, calendar: cal)
        XCTAssertEqual(leave?.first, makeDate(cal, 2027, 1, 16, 0, 0))
        XCTAssertEqual(leave?.last, makeDate(cal, 2027, 1, 17, 0, 0))
        XCTAssertEqual(leave?.kind, .other)
        var facts: AppFacts = AppFacts()
        facts.shifts = [15, 16, 17, 23].map { ShiftFact(start: makeDate(cal, 2027, 1, $0, 9, 0), end: makeDate(cal, 2027, 1, $0, 13, 0), activity: .work) }
        XCTAssertEqual(PlanChange.read("ce week-end je bosse pas", facts: facts, now: now, calendar: cal)?.shifts.map { cal.component(.day, from: $0.start) }, [16, 17])
        XCTAssertNotEqual(PlanChange.read("je bosse pas ce week-end sauf dimanche", facts: facts, now: now, calendar: cal)?.shifts.count, 2)
        XCTAssertNil(PlanChange.read("est-ce que je bosse pas ce week-end ?", facts: facts, now: now, calendar: cal))
    }
}
