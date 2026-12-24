import XCTest
import SwiftData
@testable import PersonalLifeTracker

/// Le chemin réel : passages livrés par iOS, planning enregistré, suggestions, confirmation, sessions détectées.
final class SchedulePlaceWiringTests: XCTestCase {
    private let calendar: Calendar = Calendar.current
    private let baseLatitude: Double = 48.85
    private let longitude: Double = 2.35
    private let metersPerDegree: Double = 111_194.93

    /// Il y a `days` jours, à cette heure.
    private func ago(_ days: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let day: Date = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: Date()))!
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    @MainActor
    private func visit(_ service: PlaceDiscovery, north meters: Double, from: Date, to: Date) {
        service.recordVisit(latitude: baseLatitude + meters / metersPerDegree, longitude: longitude, accuracy: 15,
                            arrival: from, departure: to, now: Date())
    }

    @MainActor
    private func world() throws -> (service: PlaceDiscovery, container: ModelContainer, defaults: UserDefaults, name: String) {
        let isolated: (defaults: UserDefaults, name: String) = makeIsolatedDefaults()
        let container: ModelContainer = try AppModelContainer.make(inMemory: true)
        return (PlaceDiscovery(container: container, defaults: isolated.defaults), container, isolated.defaults, isolated.name)
    }

    @MainActor
    private func places(_ container: ModelContainer) throws -> [Place] {
        return try container.mainContext.fetch(FetchDescriptor<Place>())
    }

    /// Domicile à 300 m du supermarché où l'on travaille : deux suggestions, chacune avec son type.
    @MainActor
    func testVisitsAndPlanningGiveHomeAndWorkThreeHundredMetersApart() throws {
        let w = try world()
        defer { w.defaults.removePersistentDomain(forName: w.name) }
        for days in 1...6 {
            visit(w.service, north: 0, from: ago(days + 1, 22, 30), to: ago(days, 7, 30))
            if days % 2 == 0 {
                w.container.mainContext.insert(PlannedShift(start: ago(days, 14), end: ago(days, 21, 30), activity: .work))
                visit(w.service, north: 300, from: ago(days, 13, 50), to: ago(days, 21, 40))
            }
        }
        let reading: PlaceReading = w.service.reading(places: [])
        XCTAssertEqual(reading.plan.suggestions.count, 2)
        let kinds: [PlaceType?] = reading.plan.suggestions.map { reading.decisions[$0.suggestion.id]?.leaning }
        XCTAssertEqual(Set(kinds), [.domicile, .taf])
        XCTAssertTrue(reading.decisions.values.allSatisfy { $0.verdict == .confident })
        let work: PlaceKindDecision? = reading.decisions.values.first { $0.leaning == .taf }
        XCTAssertEqual(work?.facts.first, "3 créneaux sur 3 correspondent")

        // Le domicile enregistré ne propose jamais de s'agrandir jusqu'au taf.
        let home: DiscoveredPlace = try XCTUnwrap(reading.plan.suggestions.map { $0.suggestion }.first {
            reading.decisions[$0.id]?.leaning == .domicile
        })
        XCTAssertTrue(w.service.confirm(home, type: .domicile, name: ""))
        let after: PlaceReading = w.service.reading(places: try places(w.container))
        XCTAssertEqual(after.plan.suggestions.count, 1)
        XCTAssertTrue(after.plan.enlargements.isEmpty)
        XCTAssertEqual(try places(w.container).first?.name, "Domicile")
        // Les nuits vues avant la confirmation restent celles du lieu : sa ligne montre la dernière.
        let saved: Place = try XCTUnwrap(try places(w.container).first)
        XCTAssertEqual(w.service.visits(at: saved).count, 6)
        XCTAssertEqual(PlacePassageReader.last(saved, events: [], discovery: w.service, now: Date()), PlacePassage(start: ago(2, 22, 30), end: ago(1, 7, 30)))
    }

    /// Deux bâtiments d'un lycée à 90 m l'un de l'autre : une suggestion, un lieu.
    @MainActor
    func testTwoSchoolBuildingsInTheSameStreetAreOnePlace() throws {
        let w = try world()
        defer { w.defaults.removePersistentDomain(forName: w.name) }
        for days in 1...6 {
            w.container.mainContext.insert(PlannedShift(start: ago(days, 8), end: ago(days, 16), activity: .education))
            visit(w.service, north: days % 2 == 0 ? 0 : 90, from: ago(days, 7, 55), to: ago(days, 16, 5))
        }
        let reading: PlaceReading = w.service.reading(places: [])
        XCTAssertEqual(reading.plan.suggestions.count, 1)
        let only: DiscoveredPlace = try XCTUnwrap(reading.plan.suggestions.first?.suggestion)
        XCTAssertEqual(reading.decisions[only.id]?.leaning, .cours)
        XCTAssertEqual(reading.decisions[only.id]?.facts.first, "6 jours de cours sur 6")
        XCTAssertTrue(w.service.confirm(only, type: .cours, name: ""))
        XCTAssertEqual(try places(w.container).count, 1)
        XCTAssertTrue(w.service.reading(places: try places(w.container)).plan.suggestions.isEmpty)
    }

    /// Corrigé une fois : ni suggestion, ni point à vérifier, même si le planning dit le contraire.
    @MainActor
    func testACorrectionNeverComesBack() throws {
        let w = try world()
        defer { w.defaults.removePersistentDomain(forName: w.name) }
        for days in 1...5 {
            w.container.mainContext.insert(PlannedShift(start: ago(days, 9), end: ago(days, 17), activity: .work))
            visit(w.service, north: 0, from: ago(days, 9), to: ago(days, 17))
        }
        let suggestion: DiscoveredPlace = try XCTUnwrap(w.service.reading(places: []).plan.suggestions.first?.suggestion)
        XCTAssertTrue(w.service.confirm(suggestion, type: .cours, name: ""))
        let after: PlaceReading = w.service.reading(places: try places(w.container))
        XCTAssertTrue(after.plan.suggestions.isEmpty)
        XCTAssertTrue(after.problems.isEmpty)
        // Sans cette réponse, le même lieu serait signalé.
        w.service.kindStore.reset()
        let doubted: PlaceReading = w.service.reading(places: try places(w.container))
        XCTAssertEqual(doubted.problems.first?.message, "« Cours » : 5 créneaux sur 5 correspondent.")
    }

    @MainActor
    func testUndoBringsTheSuggestionBackAndForgetsTheAnswer() throws {
        let w = try world()
        defer { w.defaults.removePersistentDomain(forName: w.name) }
        for days in 1...3 { visit(w.service, north: 0, from: ago(days, 18), to: ago(days, 19)) }
        let suggestion: DiscoveredPlace = try XCTUnwrap(w.service.reading(places: []).plan.suggestions.first?.suggestion)
        XCTAssertTrue(w.service.confirm(suggestion, type: .sport, name: ""))
        XCTAssertEqual(w.service.kindStore.memory.lessons.count, 1)
        for place in try places(w.container) { w.container.mainContext.delete(place) }
        w.service.restore(suggestion, previousLesson: nil)
        XCTAssertEqual(w.service.reading(places: []).plan.suggestions.count, 1)
        XCTAssertTrue(w.service.kindStore.memory.lessons.isEmpty)
    }

    // MARK: Sessions détectées

    @MainActor
    private func session(_ container: ModelContainer, _ place: Place, _ start: Date, _ end: Date?) -> WorkSession {
        let session: WorkSession = WorkSession(activity: .work, start: start, end: end, place: place, source: .gps, isConfirmed: false)
        container.mainContext.insert(session)
        return session
    }

    @MainActor
    func testWorkOutsideThePlanningIsListedAndTenMinutesInYourShopAreShopping() throws {
        let w = try world()
        defer { w.defaults.removePersistentDomain(forName: w.name) }
        let work: Place = Place(name: "Supermarché du port", type: .taf, latitude: baseLatitude, longitude: longitude)
        w.container.mainContext.insert(work)
        // Un créneau par jour, le matin : la semaine de chaque session a donc un planning.
        for days in 1...6 { w.container.mainContext.insert(PlannedShift(start: ago(days, 6), end: ago(days, 9), activity: .work)) }
        let extra: WorkSession = session(w.container, work, ago(2, 14), ago(2, 18))
        let errand: WorkSession = session(w.container, work, ago(1, 18), ago(1, 18, 11))
        w.service.sortErrands()
        XCTAssertFalse(extra.isConfirmed)
        XCTAssertEqual(errand.activity, .shopping)
        XCTAssertTrue(errand.isConfirmed)
        let listed: [WorkSession] = SchedulePlaceSessions.unplanned(context: w.container.mainContext, defaults: w.defaults)
        XCTAssertEqual(listed.map { $0.uid }, [extra.uid])
    }

    @MainActor
    func testWithoutAPlanningNothingIsChangedOrListed() throws {
        let w = try world()
        defer { w.defaults.removePersistentDomain(forName: w.name) }
        let work: Place = Place(name: "Librairie", type: .taf, latitude: baseLatitude, longitude: longitude)
        w.container.mainContext.insert(work)
        let alone: WorkSession = session(w.container, work, ago(2, 9), ago(2, 17))
        w.service.sortErrands()
        XCTAssertFalse(alone.isConfirmed)
        XCTAssertTrue(SchedulePlaceSessions.unplanned(context: w.container.mainContext, defaults: w.defaults).isEmpty)
    }

    /// Fin devinée, ou confirmation automatique coupée dans les réglages : on ne touche à rien.
    @MainActor
    func testGuessedEndsAndTheSettingAreRespected() throws {
        let w = try world()
        defer { w.defaults.removePersistentDomain(forName: w.name) }
        let work: Place = Place(name: "Supermarché du port", type: .taf, latitude: baseLatitude, longitude: longitude)
        w.container.mainContext.insert(work)
        for days in 1...6 { w.container.mainContext.insert(PlannedShift(start: ago(days, 6), end: ago(days, 9), activity: .work)) }
        let guessed: WorkSession = session(w.container, work, ago(2, 14), ago(2, 18))
        let errand: WorkSession = session(w.container, work, ago(1, 18), ago(1, 18, 11))
        PlannedConfirmation(defaults: w.defaults).addGuess(guessed.uid)
        w.defaults.set(false, forKey: PlannedConfirmation.enabledKey)
        w.service.sortErrands()
        XCTAssertFalse(guessed.isConfirmed)
        XCTAssertFalse(errand.isConfirmed)
        XCTAssertEqual(errand.activity, .work)
        XCTAssertTrue(SchedulePlaceSessions.unplanned(context: w.container.mainContext, defaults: w.defaults).isEmpty)
    }
}
