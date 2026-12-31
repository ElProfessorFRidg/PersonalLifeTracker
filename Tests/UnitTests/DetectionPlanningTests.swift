import XCTest
import SwiftData
@testable import PersonalLifeTracker

/// Une arrivée ou un départ comparé au planning.
final class DetectionPlanningTests: XCTestCase {
    private let calendar: Calendar = TestCalendar.utc
    private let shop: UUID = UUID()

    private func shift(_ from: Date, _ to: Date, place: UUID? = nil, activity: ActivityType = .work) -> ShiftFact {
        return ShiftFact(start: from, end: to, activity: activity, placeID: place)
    }

    func testClosestShiftOfTheSamePlaceAndActivityWins() {
        let morning: ShiftFact = shift(nov16(8, 0, 0), nov16(12, 0, 0))
        let afternoon: ShiftFact = shift(nov16(14, 0, 0), nov16(18, 0, 0), place: shop)
        let elsewhere: ShiftFact = shift(nov16(13, 45, 0), nov16(18, 0, 0), place: UUID())
        let lesson: ShiftFact = shift(nov16(13, 50, 0), nov16(16, 0, 0), activity: .education)
        let all: [ShiftFact] = [morning, afternoon, elsewhere, lesson]
        XCTAssertEqual(DetectionPlanning.slot(arrival: nov16(13, 48, 0), activity: .work, placeID: shop, shifts: all), afternoon)
        XCTAssertEqual(DetectionPlanning.slot(arrival: nov16(7, 0, 0), activity: .work, placeID: shop, shifts: all), morning)
        XCTAssertNil(DetectionPlanning.slot(arrival: nov16(6, 0, 0), activity: .work, placeID: shop, shifts: all))
        XCTAssertNil(DetectionPlanning.slot(arrival: nov16(20, 0, 0), activity: .work, placeID: shop, shifts: all))
    }

    /// Au taf pendant le créneau : fait. Arrivé 1 h avant à 30 min après, parti 30 min avant à 1 h 30 après.
    func testBeingThereDuringTheShiftIsEnough() {
        let slot: ShiftFact = shift(nov16(10, 0, 0), nov16(18, 0, 0))
        XCTAssertTrue(DetectionPlanning.follows(start: nov16(9, 45, 0), end: nov16(18, 15, 0), slot: slot))
        XCTAssertTrue(DetectionPlanning.follows(start: nov16(9, 0, 0), end: nov16(19, 30, 0), slot: slot))
        XCTAssertTrue(DetectionPlanning.follows(start: nov16(10, 30, 0), end: nov16(17, 30, 0), slot: slot))
        XCTAssertFalse(DetectionPlanning.follows(start: nov16(8, 59, 59), end: nov16(18, 0, 0), slot: slot))
        XCTAssertFalse(DetectionPlanning.follows(start: nov16(10, 30, 1), end: nov16(18, 0, 0), slot: slot))
        XCTAssertFalse(DetectionPlanning.follows(start: nov16(10, 0, 0), end: nov16(17, 29, 59), slot: slot))
        XCTAssertFalse(DetectionPlanning.follows(start: nov16(10, 0, 0), end: nov16(19, 30, 1), slot: slot))
    }

    func testMissedEndUsesPlannedEndOnlyWhenItIsOver() {
        let slot: ShiftFact = shift(nov16(10, 0, 0), nov16(18, 0, 0))
        XCTAssertEqual(DetectionPlanning.missedEnd(start: nov16(9, 58, 0), seenGoneAt: nov16(18, 40, 0), slot: slot), nov16(18, 0, 0))
        XCTAssertEqual(DetectionPlanning.missedEnd(start: nov16(9, 58, 0), seenGoneAt: nov16(15, 10, 0), slot: slot), nov16(15, 10, 0))
        XCTAssertEqual(DetectionPlanning.missedEnd(start: nov16(9, 58, 0), seenGoneAt: nov16(18, 40, 0), slot: nil), nov16(18, 40, 0))
    }

    func testMissedStartIsProposedOnlyInsideARunningShift() {
        let slot: ShiftFact = shift(nov16(10, 0, 0), nov16(18, 0, 0))
        XCTAssertEqual(DetectionPlanning.missedStart(seenAt: nov16(14, 5, 0), slot: slot, lastEnd: nil), nov16(10, 0, 0))
        // Arrivé à l'heure, créneau fini, ou pause de midi déjà suivie : l'heure vue reste la bonne.
        XCTAssertNil(DetectionPlanning.missedStart(seenAt: nov16(10, 12, 0), slot: slot, lastEnd: nil))
        XCTAssertNil(DetectionPlanning.missedStart(seenAt: nov16(18, 5, 0), slot: slot, lastEnd: nil))
        XCTAssertNil(DetectionPlanning.missedStart(seenAt: nov16(14, 5, 0), slot: slot, lastEnd: nov16(13, 0, 0)))
        XCTAssertNil(DetectionPlanning.missedStart(seenAt: nov16(14, 5, 0), slot: nil, lastEnd: nil))
    }

    /// Arrêter sa session sur place puis rouvrir l'app ne doit pas en relancer une.
    func testManualStopOnSiteIsNotRestarted() {
        let end: Date = nov16(17, 55, 0)
        XCTAssertTrue(DetectionPlanning.wasStoppedOnSite(lastSession: end, lastExit: nil, nextShift: nil, now: nov16(18, 10, 0)))
        XCTAssertTrue(DetectionPlanning.wasStoppedOnSite(lastSession: end, lastExit: nov16(12, 30, 0), nextShift: nil, now: nov16(18, 10, 0)))
        // Sorti depuis : revenir compte. Aucune session ici, ou trop vieille : on compte aussi.
        XCTAssertFalse(DetectionPlanning.wasStoppedOnSite(lastSession: end, lastExit: end, nextShift: nil, now: nov16(19, 0, 0)))
        XCTAssertFalse(DetectionPlanning.wasStoppedOnSite(lastSession: nil, lastExit: nil, nextShift: nil, now: nov16(18, 10, 0)))
        XCTAssertFalse(DetectionPlanning.wasStoppedOnSite(lastSession: end, lastExit: nil, nextShift: nil, now: nov17(8, 0, 0)))
        // Journée coupée : le créneau du soir reprend un quart d'heure avant.
        XCTAssertTrue(DetectionPlanning.wasStoppedOnSite(lastSession: end, lastExit: nil, nextShift: nov16(19, 0, 0), now: nov16(18, 30, 0)))
        XCTAssertFalse(DetectionPlanning.wasStoppedOnSite(lastSession: end, lastExit: nil, nextShift: nov16(19, 0, 0), now: nov16(18, 50, 0)))
    }

    /// Le planning tranche une heure en zone de doute, jamais une heure claire ni la base exacte.
    func testPlannedTimeSettlesOnlyADoubtfulHour() {
        let planned: Date = nov16(17, 30, 0)
        XCTAssertEqual(DetectionPlanning.chosenBound(nov16(17, 33, 0), planned: planned, base: .fullHours, calendar: calendar), planned)
        // Resté bien après 17:30 : l'heure vue, pas celle du planning.
        XCTAssertEqual(DetectionPlanning.chosenBound(nov16(18, 33, 0), planned: planned, base: .fullHours, calendar: calendar), nov16(18, 33, 0))
        XCTAssertNil(DetectionPlanning.chosenBound(nov16(17, 58, 0), planned: planned, base: .fullHours, calendar: calendar))
        XCTAssertNil(DetectionPlanning.chosenBound(nov16(17, 33, 0), planned: planned, base: .exact, calendar: calendar))
        XCTAssertFalse(SessionDurations.hasUnresolvedDoubt(start: nov16(10, 0, 0), end: nov16(17, 33, 0), chosenStart: nil,
                                                           chosenEnd: planned, calendar: calendar))
    }

    func testConfirmationIsOnByDefaultAndRemembersTheArrival() {
        let (defaults, name) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let memory: PlannedConfirmation = PlannedConfirmation(defaults: defaults)
        XCTAssertTrue(memory.isEnabled)
        defaults.set(false, forKey: PlannedConfirmation.enabledKey)
        XCTAssertFalse(memory.isEnabled)
        let id: UUID = UUID()
        memory.setArrival(id)
        XCTAssertEqual(memory.arrivalID, id)
        memory.setArrival(nil)
        XCTAssertNil(memory.arrivalID)
    }

    func testTextsSayThePlannedHour() {
        let question = DetectionNotificationRules.text(kind: .arrival, placeName: "Taf", placeType: .taf, bound: nov16(9, 5, 0),
                                                       planned: nov16(9, 0, 0), calendar: calendar)
        XCTAssertEqual(question.body, "T'es arrivé au taf à 09:05, prévu à 09:00. C'est bon ?")
        let arrival = DetectionNotificationRules.plannedText(kind: .arrival, placeName: "Taf", placeType: .taf, start: nov16(9, 57, 0),
                                                             end: nil, planned: nov16(10, 0, 0), calendar: calendar)
        XCTAssertEqual(arrival.body, "T'es arrivé au taf à 09:57, prévu à 10:00.")
        let day = DetectionNotificationRules.plannedText(kind: .departure, placeName: "Taf", placeType: .taf, start: nov16(9, 57, 0),
                                                         end: nov16(18, 4, 0), planned: nov16(18, 0, 0), calendar: calendar)
        XCTAssertEqual(day.body, "Taf de 09:57 à 18:04, comme prévu.")
        let late = DetectionNotificationRules.plannedText(kind: .departure, placeName: "Taf", placeType: .taf, start: nov16(9, 57, 0),
                                                          end: nov16(18, 50, 0), planned: nov16(18, 0, 0), calendar: calendar)
        XCTAssertEqual(late.body, "Taf de 09:57 à 18:50, fin prévue à 18:00.")
        let gone = DetectionNotificationRules.missedText(kind: .departure, placeName: "Taf", placeType: .taf, bound: nov16(18, 0, 0),
                                                         seenAt: nov16(18, 40, 0), calendar: calendar)
        XCTAssertEqual(gone.body, "Ton départ du taf m'a échappé. Fini à 18:00 ?")
        let there = DetectionNotificationRules.missedText(kind: .arrival, placeName: "Taf", placeType: .taf, bound: nov16(10, 0, 0),
                                                          seenAt: nov16(14, 5, 0), calendar: calendar)
        XCTAssertEqual(there.body, "Vu au taf à 14:05. Là depuis 10:00 ?")
    }

    // MARK: Planning arrivé après coup

    @MainActor
    func testLatePlanningConfirmsOnlyThePastSessionsThatFollowIt() throws {
        let (defaults, name) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let container: ModelContainer = try AppModelContainer.make(inMemory: true)
        let context: ModelContext = container.mainContext
        let now: Date = nov17(20, 0, 0)
        func detected(_ from: Date, _ to: Date) -> WorkSession {
            let session: WorkSession = WorkSession(activity: .work, start: from, end: to, source: .gps, isConfirmed: false)
            context.insert(session)
            return session
        }
        let good: WorkSession = detected(nov16(9, 55, 0), nov16(18, 6, 0))
        let early: WorkSession = detected(nov17(9, 55, 0), nov17(16, 30, 0))
        context.insert(PlannedShift(start: nov16(10, 0, 0), end: nov16(18, 0, 0), activity: .work))
        context.insert(PlannedShift(start: nov17(10, 0, 0), end: nov17(18, 0, 0), activity: .work))
        try context.save()
        let memory: PlannedConfirmation = PlannedConfirmation(defaults: defaults)

        // Une fin proposée par l'app n'est jamais confirmée sans réponse.
        memory.addGuess(good.uid)
        XCTAssertEqual(memory.confirmPast(in: context, base: .fullHours, now: now), 0)
        XCTAssertFalse(good.isConfirmed)

        defaults.removePersistentDomain(forName: name)
        XCTAssertEqual(memory.confirmPast(in: context, base: .fullHours, now: now), 1)
        XCTAssertTrue(good.isConfirmed)
        XCTAssertFalse(early.isConfirmed)
        XCTAssertEqual(good.startDate, nov16(9, 55, 0))
    }

    // MARK: Sortie courte (scénario E)

    func testThirtyMinutesOutThenBackIsABreak() {
        XCTAssertTrue(DetectionPlanning.isBreak(left: nov16(12, 0), back: nov16(12, 30), plannedEnd: nil, limitMinutes: 45))
        XCTAssertTrue(DetectionPlanning.isBreak(left: nov16(12, 0), back: nov16(12, 45), plannedEnd: nov16(16, 0), limitMinutes: 45))
    }

    func testLongExitDisabledSettingOrEndOfShiftStartsANewSession() {
        XCTAssertFalse(DetectionPlanning.isBreak(left: nov16(12, 0), back: nov16(12, 46), plannedEnd: nil, limitMinutes: 45))
        XCTAssertFalse(DetectionPlanning.isBreak(left: nov16(12, 0), back: nov16(12, 10), plannedEnd: nil, limitMinutes: 0))
        XCTAssertFalse(DetectionPlanning.isBreak(left: nov16(11, 50), back: nov16(12, 20), plannedEnd: nov16(12, 0), limitMinutes: 45))
        XCTAssertFalse(DetectionPlanning.isBreak(left: nov16(12, 0), back: nov16(12, 0), plannedEnd: nil, limitMinutes: 45))
    }

    // MARK: Passages

    /// Resté chez soi, app rouverte deux fois : 00:45, 09:50 et 10:40 sont le même passage.
    func testReopeningTheAppAtHomeIsNotANewVisit() {
        let noted: [Date] = [nov16(10, 40), nov16(0, 45), nov16(9, 50)]
        XCTAssertEqual(DetectionPlanning.visits(noted: noted, entries: [], exits: []), [nov16(0, 45)])
        XCTAssertEqual(DetectionPlanning.visits(noted: noted, entries: [nov16(0, 45)], exits: []), [nov16(0, 45)])
        XCTAssertEqual(DetectionPlanning.visits(noted: [], entries: [nov16(8, 0)], exits: [nov16(9, 0)]), [])
    }

    /// Le GPS sort et rentre tout seul en quelques minutes : toujours le même passage, même plusieurs fois de suite.
    func testShortGpsJumpsKeepTheSameVisit() {
        let jumps: [Date] = [nov16(9, 50), nov16(10, 40)]
        XCTAssertEqual(DetectionPlanning.visits(noted: [nov16(0, 45)] + jumps, entries: jumps, exits: [nov16(9, 44), nov16(10, 26)]), [nov16(0, 45)])
    }

    func testARealAbsenceStartsANewVisit() {
        // Parti à 8 h, rentré à 18 h, avec un saut du GPS juste en rentrant : l'absence de 10 h compte quand même.
        XCTAssertEqual(DetectionPlanning.visits(noted: [nov16(0, 45), nov16(18, 4)], entries: [nov16(18, 0), nov16(18, 4)],
                                                exits: [nov16(8, 0), nov16(18, 2)]), [nov16(0, 45), nov16(18, 4)])
        XCTAssertEqual(DetectionPlanning.visits(noted: [nov16(8, 0), nov16(12, 15)], entries: [], exits: [nov16(12, 0)]), [nov16(8, 0), nov16(12, 15)])
        // iOS a vu l'entrée mais jamais la sortie.
        XCTAssertEqual(DetectionPlanning.visits(noted: [nov16(8, 0), nov16(18, 0)], entries: [nov16(8, 0), nov16(18, 0)], exits: []),
                       [nov16(8, 0), nov16(18, 0)])
    }

    /// Le passage de cette nuit est noté et tu n'es pas ressorti : ouvrir l'app n'en note pas un autre. Un lieu de travail n'est pas concerné.
    @MainActor
    func testOpeningTheAppAtHomeAfterAnArrivalIsIgnored() throws {
        let context: ModelContext = ModelContext(try AppModelContainer.make(inMemory: true))
        let home = DetectionPlace(uid: UUID(), name: "Domicile", type: .domicile)
        XCTAssertFalse(GeofenceService.isStillThere(home, in: context))
        context.insert(DetectionEvent(kind: .visitNoted, date: nov16(0, 45), placeUID: home.uid))
        context.insert(DetectionEvent(kind: .regionExited, date: nov16(9, 0), placeUID: UUID()))
        XCTAssertTrue(GeofenceService.isStillThere(home, in: context))
        XCTAssertFalse(GeofenceService.isStillThere(DetectionPlace(uid: home.uid, name: "Taf", type: .taf), in: context))
        context.insert(DetectionEvent(kind: .regionExited, date: nov16(10, 0), placeUID: home.uid))
        XCTAssertFalse(GeofenceService.isStillThere(home, in: context))
    }
}
