import XCTest
@testable import PersonalLifeTracker

/// Cartes « à ajouter » de l'onglet Lieux : ordre, question, réponses et textes de passage.
final class PlaceProposalRulesTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.paris
    /// Lundi 23 novembre 2026, 15:00.
    private let now: Date = makeDate(TestCalendar.paris, 2026, 11, 23, 15, 0)

    private func day(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { return makeDate(calendar, 2026, 11, day, hour, minute) }

    private func visit(_ arrival: Date, minutes: Double) -> PlaceVisitObservation {
        return PlaceVisitObservation(arrival: arrival, departure: arrival.addingTimeInterval(minutes * 60), accuracy: 20)
    }

    private func stop(_ visits: [PlaceVisitObservation], context: DiscoveredPlaceContext? = nil) -> DiscoveredPlace {
        return DiscoveredPlace(latitude: 48.85, longitude: 2.35, arrivals: visits.map { (v: PlaceVisitObservation) -> Date in return v.arrival },
                               visits: visits, context: context)
    }

    private func decision(_ leaning: PlaceType?, facts: [String] = []) -> PlaceKindDecision {
        return PlaceKindDecision(leaning: leaning, confidence: 60, verdict: .ask, reasons: [], facts: facts, scores: [:], patternKey: "test",
                                 conflict: nil, statement: "", question: "", explanation: "", isErrandToo: false, isProven: false)
    }

    private func here(since: Date? = nil, isSeenNow: Bool = true) -> PlaceHere {
        return PlaceHere(latitude: 48.86, longitude: 2.36, accuracy: 12, since: since, isSeenNow: isSeenNow)
    }

    private func proposals(_ suggestions: [DiscoveredPlace], decisions: [UUID: PlaceKindDecision] = [:], here: PlaceHere? = nil,
                           spot: PlaceHereSpot? = nil, hint: PlaceType? = nil, missing: [PlaceType] = []) -> [PlaceProposal] {
        return PlaceProposalRules.proposals(suggestions: suggestions, decisions: decisions, here: here, spot: spot, hint: hint,
                                            missing: missing, now: now, calendar: calendar)
    }

    // MARK: Endroit où tu es

    func testUnknownPlaceComesFirstWithoutPretendingToKnowIt() throws {
        let shop: DiscoveredPlace = stop([visit(day(20, 10), minutes: 60)])
        let made: [PlaceProposal] = proposals([shop], here: here(since: day(23, 14, 28)), spot: .new, missing: [.domicile, .taf, .cours])
        XCTAssertEqual(made.map { $0.id }, ["ici", shop.id.uuidString])
        let first: PlaceProposal = try XCTUnwrap(made.first)
        XCTAssertNil(first.stop)
        XCTAssertNil(first.guess)
        XCTAssertEqual(first.question, "C'est quoi, cet endroit ?")
        XCTAssertEqual(first.presence, "Tu y es depuis 14:28")
        XCTAssertEqual(first.answers.map { $0.title }, ["Domicile", "Taf", "École", "Courses"])
    }

    func testHintIsAskedOnlyWhenThatPlaceIsMissing() {
        let asked: [PlaceProposal] = proposals([], here: here(), spot: .new, hint: .domicile, missing: [.domicile])
        XCTAssertEqual(asked.first?.guess?.type, .domicile)
        XCTAssertEqual(asked.first?.question, "Tu habites ici ?")
        let known: [PlaceProposal] = proposals([], here: here(), spot: .new, hint: .domicile, missing: [.taf])
        XCTAssertNil(known.first?.guess)
    }

    func testSavedOrIgnoredPlaceIsNotProposed() {
        XCTAssertTrue(proposals([], here: here(), spot: .saved).isEmpty)
        XCTAssertTrue(proposals([], here: here(), spot: .ignored).isEmpty)
    }

    func testSuggestionWhereYouAreIsOneCardAndComesFirst() {
        let work: DiscoveredPlace = stop([visit(day(19, 9), minutes: 240)])
        let other: DiscoveredPlace = stop([visit(day(20, 10), minutes: 60)])
        let made: [PlaceProposal] = proposals([work, other], decisions: [work.id: decision(.taf)], here: here(), spot: .suggested(other.id),
                                              missing: [.taf])
        XCTAssertEqual(made.map { $0.id }, [other.id.uuidString, work.id.uuidString])
        XCTAssertEqual(made.map { $0.presence }, ["Tu y es depuis au moins 15:00", nil])
    }

    /// Un arrêt sans avis, pendant un créneau : l'heure aide, mais pas pour les autres arrêts.
    func testHintAlsoHelpsAnUndecidedStopWhereYouAre() {
        let undecided: DiscoveredPlace = stop([visit(day(19, 9), minutes: 240)])
        let other: DiscoveredPlace = stop([visit(day(20, 10), minutes: 60)])
        let made: [PlaceProposal] = proposals([undecided, other], decisions: [undecided.id: decision(nil)], here: here(),
                                              spot: .suggested(undecided.id), hint: .taf, missing: [.taf])
        XCTAssertEqual(made.map { $0.question }, ["C'est ton taf ?", "C'est quoi, cet endroit ?"])
        XCTAssertEqual(made.map { $0.guess?.type }, [.taf, nil])
    }

    // MARK: Ordre

    func testMissingPlacesComeBeforeTheOthers() {
        let shop: DiscoveredPlace = stop([visit(day(20, 10), minutes: 60)])
        let home: DiscoveredPlace = stop([visit(day(19, 22), minutes: 540)])
        let made: [PlaceProposal] = proposals([shop, home], decisions: [shop.id: decision(.courses), home.id: decision(.domicile)],
                                              missing: [.domicile])
        XCTAssertEqual(made.map { $0.guess?.type }, [.domicile, .courses])
    }

    func testMissingPlaceAlreadyGuessedIsNotAskedTwice() {
        let home: DiscoveredPlace = stop([visit(day(19, 22), minutes: 540)])
        let made: [PlaceProposal] = proposals([home], decisions: [home.id: decision(.domicile)], missing: [.domicile, .taf])
        XCTAssertEqual(PlaceProposalRules.unproposed([.home, .work], proposals: made), [.work])
        XCTAssertEqual(PlaceProposalRules.unproposed([.home, .work], proposals: []), [.home, .work])
    }

    // MARK: Contenu d'une carte

    func testNameFoundInMapsIsShownWhereYouAre() {
        let known: DiscoveredPlaceContext = DiscoveredPlaceContext(name: "Fac de lettres", address: "3 rue des Lettres", category: .cours)
        let made: [PlaceProposal] = PlaceProposalRules.proposals(suggestions: [], decisions: [:], here: here(), spot: .new, hereContext: known,
                                                                 hint: nil, missing: [], now: now, calendar: calendar)
        XCTAssertEqual(made.first?.address, "Fac de lettres, 3 rue des Lettres")
        XCTAssertNil(made.first?.guess)
    }

    func testListTitleNeverStatesAGuessAsAFact() {
        let work: DiscoveredPlace = stop([visit(day(19, 9), minutes: 240)])
        XCTAssertEqual(proposals([work], decisions: [work.id: decision(.taf)]).first?.title, "Taf possible")
        XCTAssertEqual(proposals([work]).first?.title, "Endroit repéré")
    }

    func testCardShowsNameHabitsAndProof() throws {
        let visits: [PlaceVisitObservation] = [visit(day(16, 14, 30), minutes: 210), visit(day(17, 14, 20), minutes: 215),
                                               visit(day(19, 14, 40), minutes: 200)]
        let context: DiscoveredPlaceContext = DiscoveredPlaceContext(name: "Supérette du Canal", address: "12 quai du Canal", category: nil)
        let work: DiscoveredPlace = stop(visits, context: context)
        let card: PlaceProposal = try XCTUnwrap(proposals([work], decisions: [work.id: decision(.taf, facts: ["3 créneaux sur 3 correspondent"])]).first)
        XCTAssertEqual(card.question, "C'est ton taf ?")
        XCTAssertEqual(card.address, "Supérette du Canal, 12 quai du Canal")
        XCTAssertEqual(card.facts, ["Lun., mar. et jeu., vers 14:30, environ 3 h 30",
                                    "3 passages, le dernier jeudi 19 novembre à 14:40 · 3 créneaux sur 3 correspondent"])
        XCTAssertEqual(card.answers.map { $0.title }, ["Taf", "École", "Domicile", "Courses"])
        XCTAssertEqual(card.guess?.type, .taf)
    }

    func testMergedBuildingsAreSaid() throws {
        var school: DiscoveredPlace = stop([visit(day(19, 9), minutes: 180)])
        school.mergedIDs = [school.id, UUID()]
        let card: PlaceProposal = try XCTUnwrap(proposals([school]).first)
        XCTAssertEqual(card.facts.last, "2 bâtiments réunis")
        XCTAssertNil(card.address)
    }

    // MARK: Textes de passage

    func testPresenceNeverClaimsMoreThanKnown() {
        XCTAssertEqual(PlacePassageText.presence(here(since: day(22, 23, 5)), now: now, calendar: calendar), "Tu y es depuis hier, 23:05")
        XCTAssertEqual(PlacePassageText.presence(here(since: day(23, 14, 28), isSeenNow: false), now: now, calendar: calendar), "Arrivée à 14:28")
        XCTAssertEqual(PlacePassageText.presence(here(since: day(22, 23, 5), isSeenNow: false), now: now, calendar: calendar), "Arrivée hier à 23:05")
    }

    func testSingleVisitSaysTheExactHours() {
        let one: PlaceVisitObservation = visit(day(22, 14, 28), minutes: 215)
        XCTAssertEqual(PlacePassageText.habits(arrivals: [one.arrival], visits: [one], now: now, calendar: calendar), "Hier, 14:28 à 18:03")
        XCTAssertEqual(PlacePassageText.habits(arrivals: [one.arrival], visits: [], now: now, calendar: calendar), "Hier, arrivée à 14:28")
        XCTAssertNil(PlacePassageText.count([one.arrival], now: now, calendar: calendar))
        XCTAssertNil(PlacePassageText.habits(arrivals: [], visits: [], now: now, calendar: calendar))
    }

    func testWeekNamesAreShort() {
        let week: [Date] = [day(16, 9), day(17, 9), day(18, 9), day(19, 9), day(20, 9)]
        XCTAssertEqual(PlacePassageText.habits(arrivals: week, visits: [], now: now, calendar: calendar), "En semaine, vers 09:00")
        let weekend: [Date] = [day(21, 11), day(22, 11)]
        XCTAssertEqual(PlacePassageText.habits(arrivals: weekend, visits: [], now: now, calendar: calendar), "Le week-end, vers 11:00")
        let tuesdays: [Date] = [day(10, 18), day(17, 18)]
        XCTAssertEqual(PlacePassageText.habits(arrivals: tuesdays, visits: [], now: now, calendar: calendar), "Le mardi, vers 18:00")
    }

    func testUsualHourCrossesMidnightAndDisappearsWhenHoursVary() {
        let nights: [Date] = [day(17, 23, 30), day(19, 0, 30)]
        XCTAssertEqual(PlacePassageText.habits(arrivals: nights, visits: [], now: now, calendar: calendar), "Mar. et jeu., vers 00:00")
        let mixed: [Date] = [day(17, 8), day(19, 19)]
        XCTAssertEqual(PlacePassageText.habits(arrivals: mixed, visits: [], now: now, calendar: calendar), "Mar. et jeu.")
    }
}
