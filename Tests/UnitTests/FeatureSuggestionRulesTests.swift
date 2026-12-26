import XCTest
@testable import PersonalLifeTracker

final class FeatureSuggestionRulesTests: XCTestCase {
    private let cal: Calendar = TestCalendar.paris
    private let home: PlaceFact = PlaceFact(name: "Maison", type: .domicile, latitude: 48.85, longitude: 2.35)
    private let work: PlaceFact = PlaceFact(name: "Magasin", type: .taf, latitude: 48.90, longitude: 2.35)

    /// Lundi 16 novembre 2026, 08:00.
    private var now: Date { return at(16, 8) }

    private func at(_ day: Int, _ hour: Int) -> Date { return makeDate(cal, 2026, 11, day, hour, 0) }

    private func shift(_ day: Int, _ from: Int, _ to: Int) -> ShiftFact {
        return ShiftFact(start: at(day, from), end: at(day, to), placeID: work.id)
    }

    private func next(_ facts: AppFacts, active: Set<String> = [], answered: Set<String> = [], last: Date? = nil) -> FeatureSuggestion? {
        return FeatureSuggestionRules.next(facts: facts, active: active, answered: answered, lastAnswer: last, now: now, calendar: cal)
    }

    func testNothingToSayWithoutData() {
        XCTAssertNil(next(AppFacts()))
    }

    func testEarlyMorningsSuggestTheAlarmThenTheTrip() {
        var facts: AppFacts = AppFacts()
        facts.places = [home, work]
        facts.shifts = [shift(17, 9, 13), shift(18, 14, 18), shift(19, 8, 12)]
        XCTAssertEqual(next(facts), FeatureSuggestion(moduleID: "wake_alarm", title: "Un réveil réglé sur ton planning ?", reason: "Mardi 17 novembre, Taf à 09:00"))
        XCTAssertEqual(next(facts, active: ["wake_alarm"])?.moduleID, "travel_departure")
        XCTAssertEqual(next(facts, answered: ["wake_alarm"])?.reason, "Mardi 17 novembre, Taf à 09:00, Magasin")
        // Un seul matin tôt ne suffit pas.
        facts.shifts = [shift(17, 9, 13), shift(18, 14, 18)]
        XCTAssertEqual(next(facts)?.moduleID, "travel_departure")
    }

    func testOneAnswerThenTwoQuietDays() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [shift(17, 9, 13), shift(19, 8, 12)]
        XCTAssertNil(next(facts, last: at(15, 9)))
        XCTAssertNotNil(next(facts, last: at(14, 8)))
    }

    func testShortNightAndLeave() {
        var facts: AppFacts = AppFacts()
        facts.shifts = [shift(18, 17, 23), shift(19, 9, 13)]
        XCTAssertEqual(next(facts)?.reason, "Mercredi 18 novembre, fin à 23:00, reprise à 09:00")
        facts.shifts = []
        facts.leaves = [LeaveFact(startDay: at(20, 0), endDay: at(20, 0))]
        XCTAssertNil(next(facts))
        facts.leaves = [LeaveFact(startDay: at(20, 0), endDay: at(24, 0))]
        XCTAssertEqual(next(facts)?.moduleID, "vacation_mode")
    }

    func testBreaksNeedThreeLongDaysWithoutPause() {
        var facts: AppFacts = AppFacts()
        facts.sessions = [2, 4].map { SessionFact(start: at($0, 9), end: at($0, 17)) }
        XCTAssertNil(next(facts))
        facts.sessions.append(SessionFact(start: at(6, 9), end: at(6, 16)))
        XCTAssertEqual(next(facts)?.reason, "3 journées de plus de 6 h en un mois")
        facts.sessions[2].unpaid = [BreakInterval(start: at(6, 12), end: at(6, 13))]
        XCTAssertNil(next(facts))
    }

    func testContractsAndSites() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: at(1, 0), employerName: "A"), ContractFact(start: at(1, 0), employerName: "B")]
        XCTAssertEqual(next(facts)?.moduleID, "multi_employer")
        facts.contracts = [ContractFact(kind: .stage, start: at(1, 0), employerName: "A")]
        XCTAssertEqual(next(facts)?.title, "Tenir ton carnet de stage ?")
        facts.contracts = []
        let other: PlaceFact = PlaceFact(name: "Dépôt")
        facts.places = [work, other]
        facts.sessions = [SessionFact(start: at(12, 9), end: at(12, 11), placeID: work.id), SessionFact(start: at(12, 12), end: at(12, 15), placeID: other.id)]
        XCTAssertEqual(next(facts)?.reason, "Jeudi 12 novembre, Magasin puis Dépôt")
    }

    func testParcoursupOnlyInABacYear() {
        func offer(_ isBac: Bool, _ now: Date) -> FeatureSuggestion? {
            return FeatureSuggestionRules.next(facts: AppFacts(), active: [], answered: [], lastAnswer: nil, isBac: isBac, now: now, calendar: cal)
        }
        let december: Date = makeDate(cal, 2026, 12, 25, 10, 0)
        XCTAssertEqual(offer(true, december), FeatureSuggestion(moduleID: "parcoursup", title: "Te rappeler les dates de Parcoursup ?", reason: "Inscription et vœux ouverts, dans 24 jours"))
        XCTAssertNil(offer(false, december))
        XCTAssertNil(offer(true, now))
        XCTAssertNil(offer(true, makeDate(cal, 2027, 7, 1, 10, 0)))
    }

    func testAnEndingContractOffersToTrackApplications() {
        var facts: AppFacts = AppFacts()
        facts.contracts = [ContractFact(start: at(1, 0), end: at(26, 0), weeklyHours: 13)]
        XCTAssertEqual(next(facts)?.moduleID, "job_hunt")
        XCTAssertEqual(next(facts)?.reason, "Ton contrat finit dans 10 jours")
        facts.contracts.append(ContractFact(start: at(27, 0)))
        XCTAssertNil(next(facts))
    }

    func testAPlannedLeaveOffersToCountTheDays() {
        var facts: AppFacts = AppFacts()
        facts.leaves = [LeaveFact(startDay: at(28, 0), endDay: at(30, 0))]
        XCTAssertEqual(next(facts)?.moduleID, "big_day")
        XCTAssertEqual(next(facts)?.reason, "Dans 12 jours")
        facts.leaves = [LeaveFact(startDay: at(28, 0), endDay: at(30, 0), kind: "sick")]
        XCTAssertNil(next(facts))
    }

    func testShopVisitsAndExams() {
        var facts: AppFacts = AppFacts()
        let shop: PlaceFact = PlaceFact(name: "Marché", type: .courses)
        facts.places = [shop]
        facts.sessions = [2, 9].map { SessionFact(activity: .shopping, start: at($0, 18), end: at($0, 19), placeID: shop.id) }
        XCTAssertNil(next(facts))
        facts.sessions.append(SessionFact(activity: .shopping, start: at(14, 18), end: at(14, 19), placeID: shop.id))
        XCTAssertEqual(next(facts)?.reason, "3 passages en un mois, Marché")
        func offer(_ exam: Date) -> String? {
            return FeatureSuggestionRules.next(facts: AppFacts(), active: [], answered: [], lastAnswer: nil, exam: exam, now: now, calendar: cal)?.reason
        }
        XCTAssertEqual(offer(at(28, 8)), "Ton examen est dans 12 jours")
        XCTAssertNil(offer(at(17, 8)))
    }

    func testTheLastDaysBeforePay() {
        func offer(_ payday: Date) -> FeatureSuggestion? {
            return FeatureSuggestionRules.next(facts: AppFacts(), active: [], answered: [], lastAnswer: nil, payday: payday, now: now, calendar: cal)
        }
        XCTAssertEqual(offer(at(24, 0))?.moduleID, "until_payday")
        XCTAssertNil(offer(at(17, 0)))
    }

    /// Un contrat qui commence dans un magasin : ses codes sont à apprendre maintenant.
    func testTillCodesAreOfferedToABeginner() {
        let now: Date = makeDate(cal, 2027, 1, 13, 12, 0)
        func offer(_ name: String, since days: Int) -> String? {
            var facts: AppFacts = AppFacts()
            facts.contracts = [ContractFact(start: cal.date(byAdding: .day, value: -days, to: now) ?? now, employerName: name)]
            return FeatureSuggestionRules.next(facts: facts, active: [], answered: [], lastAnswer: nil, now: now, calendar: cal)?.moduleID
        }
        XCTAssertEqual(offer("Carrefour City", since: 5), "till_codes")
        XCTAssertNil(offer("Carrefour City", since: 60))
        XCTAssertNil(offer("Mairie", since: 5))
    }

    func testSixDaysInARow() {
        var facts: AppFacts = AppFacts()
        facts.shifts = (17...22).map { shift($0, 14, 18) }
        XCTAssertEqual(next(facts)?.reason, "6 jours d'affilée jusqu'au dimanche 22 novembre")
        XCTAssertNil(next(facts, active: ["rest_alert"]))
    }

    func testEverySuggestedFunctionExists() {
        for id in ["parcoursup", "job_hunt", "big_day", "wake_alarm", "travel_departure", "short_night", "vacation_mode", "resolutions", "multi_employer", "internship_log", "breaks", "multi_site", "rest_alert", "shopping_list", "wallet_cards", "till_codes", "until_payday", "flashcards", "homework", "morning_brief"] {
            XCTAssertEqual(ModuleRegistry.definition(for: id)?.isAvailable, true, id)
        }
    }
}
