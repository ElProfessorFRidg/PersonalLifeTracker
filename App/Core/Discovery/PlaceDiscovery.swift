import Foundation
import CoreLocation
import SwiftData
import Observation
#if canImport(UIKit)
import UIKit
#endif

/// Ce que l'app comprend des lieux à un instant : une seule passe sur les passages, le planning et l'emploi du temps.
struct PlaceReading {
    var plan: PlaceSuggestionPlan = PlaceSuggestionPlan()
    /// Avis sur chaque suggestion.
    var decisions: [UUID: PlaceKindDecision] = [:]
    var problems: [PlaceAuditProblem] = []
    /// Type que l'heure laisse penser pour l'endroit où tu es.
    var hint: PlaceType? = nil
}

@MainActor
@Observable
final class PlaceDiscovery: NSObject, CLLocationManagerDelegate {
    private(set) var candidates: [DiscoveredPlace] = []
    private(set) var error: String?
    private(set) var confirmationError: String?
    /// Lieu créé par la dernière confirmation, nil si un lieu enregistré couvrait déjà l'arrêt.
    private(set) var confirmedPlaceUID: UUID?
    private(set) var isMonitoring = false
    private(set) var hasPreciseLocation = false
    private(set) var canMonitorVisits = false
    private(set) var needsPermissionRequest = false
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored let kindStore: PlaceKindStore
    /// Une visite vient d'être livrée : une heure proposée peut devenir la vraie.
    @ObservationIgnored var onVisit: (@MainActor () -> Void)? = nil
    private var pending: [PendingPlaceVisit] = []
    @ObservationIgnored private var lookups: Set<UUID> = []
    /// Passages dans les lieux enregistrés.
    private var known: PlaceIdentityHistory = PlaceIdentityHistory()
    /// Où tu es d'après les positions lues par l'app.
    private(set) var track: PlaceStayTrack = PlaceStayTrack()
    @ObservationIgnored private var savedTrack: PlaceStayTrack = PlaceStayTrack()
    @ObservationIgnored private var bundledBreaks: [SchoolBreak]? = nil
    @ObservationIgnored private var lastInput: ReadingInput? = nil
    @ObservationIgnored private var lastReading: PlaceReading = PlaceReading()
    private static let knownKey = "plt.discovery.stops.known.v1"
    private static let key = "plt.discovery.stops.v1"
    private static let pendingKey = "plt.discovery.pending.v1"
    private static let trackKey = "plt.discovery.stay.v1"

    init(container: ModelContainer, defaults: UserDefaults = .standard) {
        self.container = container
        self.defaults = defaults
        self.kindStore = PlaceKindStore(defaults: defaults)
        super.init()
        do {
            if let data = defaults.data(forKey: Self.key) {
                candidates = try JSONRepair.read([DiscoveredPlace].self, from: data)
            }
            if let data = defaults.data(forKey: Self.pendingKey) {
                pending = try JSONRepair.read([PendingPlaceVisit].self, from: data)
            }
            if let data = defaults.data(forKey: Self.trackKey) {
                track = try JSONRepair.read(PlaceStayTrack.self, from: data, defaultValue: PlaceStayTrack())
            } else {
                track.awayAt = Self.lastExit(in: container.mainContext)
            }
            savedTrack = track
            if let data = defaults.data(forKey: Self.knownKey) {
                known = try JSONRepair.read(PlaceIdentityHistory.self, from: data, defaultValue: PlaceIdentityHistory())
            }
        } catch { self.error = "Lecture de l’historique des lieux impossible." }
        manager.delegate = self
        #if canImport(UIKit)
        NotificationCenter.default.addObserver(self, selector: #selector(appDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        #endif
    }

    #if canImport(UIKit)
    @objc private func appDidBecomeActive() {
        sortErrands()
    }
    #endif

    /// Un passage éclair dans son propre magasin, hors créneau, devient des courses.
    func sortErrands(now: Date = Date()) {
        let changed: [UUID] = SchedulePlaceSessions.sortErrands(context: container.mainContext, defaults: defaults, now: now)
        #if canImport(UIKit)
        for uid in changed { NotificationCoordinator.sessionAnswered(uid) }
        #endif
    }

    func refresh() {
        sortErrands()
        let active = ModuleStore.isActive("place_discovery", in: defaults)
        canMonitorVisits = manager.authorizationStatus == .authorizedAlways
        needsPermissionRequest = manager.authorizationStatus == .notDetermined
        hasPreciseLocation = manager.accuracyAuthorization == .fullAccuracy
        let shouldMonitor = active && canMonitorVisits && hasPreciseLocation
        guard shouldMonitor != isMonitoring else { return }
        isMonitoring = shouldMonitor
        if shouldMonitor { manager.startMonitoringVisits() }
        else {
            manager.stopMonitoringVisits()
            pending.removeAll()
            defaults.removeObject(forKey: Self.pendingKey)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in self?.refresh() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        let latitude = visit.coordinate.latitude
        let longitude = visit.coordinate.longitude
        let accuracy = visit.horizontalAccuracy
        let arrival = visit.arrivalDate
        let departure = visit.departureDate
        let now = Date()
        Task { @MainActor [weak self] in
            guard let self, self.isMonitoring else { return }
            self.recordVisit(latitude: latitude, longitude: longitude, accuracy: accuracy,
                             arrival: arrival, departure: departure, now: now)
            self.onVisit?()
        }
    }

    func recordVisit(latitude: Double, longitude: Double, accuracy: Double,
                     arrival: Date, departure: Date, now: Date) {
        guard ModuleStore.isActive("place_discovery", in: defaults) else { return }
        let usableFix = PlaceDiscoveryRules.validFix(latitude: latitude, longitude: longitude, accuracy: accuracy)
        let canCompleteKnownArrival = departure <= now && arrival != .distantPast && accuracy > 100 && accuracy <= 200
            && PlaceDiscoveryRules.validFix(latitude: latitude, longitude: longitude, accuracy: 0)
        guard usableFix || canCompleteKnownArrival else { return }
        let cutoff = now.addingTimeInterval(-PlaceDiscoveryRules.history)
        let oldPendingCount = pending.count
        pending.removeAll { $0.arrival < cutoff }
        let matchingIndices = pending.indices.filter { index in
            let visit = pending[index]
            let arrivalDifference = abs(visit.arrival.timeIntervalSince(arrival))
            let meters = PlaceDiscoveryRules.distance(latitude, longitude, visit.latitude, visit.longitude)
            let span = departure.timeIntervalSince(visit.arrival)
            guard departure == .distantFuture || (span > 0 && span <= 3 * 86400) else { return false }
            if !usableFix {
                return visit.accuracy <= 65 && arrivalDifference < 2 * 60 && meters <= 75
            }
            let sameArrival = arrival == .distantPast || arrivalDifference < 10 * 60
            return sameArrival && PlaceDiscoveryRules.isSamePlace(distance: meters, accuracy: max(accuracy, visit.accuracy))
        }
        guard usableFix || matchingIndices.count == 1 else { return }
        let matchIndex = matchingIndices.max { pending[$0].arrival < pending[$1].arrival }

        if departure == .distantFuture {
            guard arrival >= cutoff, arrival <= now else { return }
            let visit = PendingPlaceVisit(latitude: latitude, longitude: longitude, arrival: arrival, accuracy: accuracy)
            if let matchIndex {
                if pending[matchIndex].accuracy > accuracy { pending[matchIndex] = visit }
            } else {
                pending.append(visit)
                pending = Array(pending.sorted { $0.arrival < $1.arrival }.suffix(24))
            }
            persistPending()
            return
        }
        guard departure <= now else { return }
        let previous = matchIndex.map { pending.remove(at: $0) }
        if pending.count != oldPendingCount { persistPending() }
        let start = previous?.arrival ?? arrival
        let bestFix = previous.flatMap { $0.accuracy < accuracy ? $0 : nil }
        let stopLatitude = bestFix?.latitude ?? latitude
        let stopLongitude = bestFix?.longitude ?? longitude
        let stopAccuracy = bestFix?.accuracy ?? accuracy
        do {
            let places = try container.mainContext.fetch(FetchDescriptor<Place>())
            if let place = places.first(where: { isKnown(stopLatitude, stopLongitude, place: $0) }) {
                known.record(placeID: place.uid, visit: PlaceVisitObservation(arrival: start, departure: departure, accuracy: stopAccuracy),
                             now: now)
                known.keepOnly(Set(places.map { (p: Place) -> UUID in return p.uid }))
                persistKnown()
                sortErrands(now: now)
                return
            }
            var updated = candidates
            PlaceDiscoveryRules.record(in: &updated, latitude: stopLatitude, longitude: stopLongitude,
                                       accuracy: stopAccuracy, arrival: start, departure: departure, now: now)
            error = nil
            if updated != candidates {
                candidates = updated
                persist()
            }
        } catch { self.error = "Lecture des lieux enregistrés impossible." }
    }

    // MARK: Lecture

    /// Tout ce dont dépend une lecture : rien n'est recalculé tant que rien ne change.
    private struct ReadingInput: Equatable {
        let candidates: [DiscoveredPlace]
        let places: [PlaceSnapshot]
        let schedule: SchedulePlaceContext
        let memory: PlaceKindMemory
        let contracts: Set<UUID>
        let quarter: Int
    }

    private func snapshots(of places: [Place]) -> [PlaceSnapshot] {
        return places.map { (p: Place) -> PlaceSnapshot in
            var copy: PlaceSnapshot = p.snapshot
            copy.visits = known.merged(with: copy.visits, placeID: p.uid)
            return copy
        }
    }

    /// Sessions et visites terminées dans un lieu enregistré.
    func visits(at place: Place) -> [PlaceVisitObservation] {
        return known.merged(with: place.snapshot.visits, placeID: place.uid)
    }

    /// Heures passées au taf sans créneau prévu, signalées une fois chacune.
    func unplannedProblems(now: Date = Date()) -> [PlaceAuditProblem] {
        return SchedulePlaceSessions.unplanned(context: container.mainContext, defaults: defaults, now: now)
            .compactMap { (s: WorkSession) -> PlaceAuditProblem? in
                guard let end = s.endDate, let place = s.place else { return nil }
                let day: String = PlaceFormat.dayLabel(s.startDate, now: now, calendar: s.calendar)
                let hours: String = "\(Formatting.clock(s.startDate, calendar: s.calendar)) à \(Formatting.clock(end, calendar: s.calendar))"
                return PlaceAuditProblem(id: "shift-" + s.uid.uuidString,
                                         message: "\(DonneesText.capitalized(day)), \(hours) à « \(place.name) » : rien dans ton planning.",
                                         fixTitle: "Ajouter ce créneau", fix: .addShift(sessionID: s.uid), priority: 1)
            }
    }

    func schedule(now: Date = Date()) -> SchedulePlaceContext {
        let breaks: [SchoolBreak] = bundledBreaks ?? SchoolCalendarStore(defaults: defaults).bundledData().breaks
        bundledBreaks = breaks
        return SchedulePlaceLoader.load(context: container.mainContext, defaults: defaults, timetable: SchoolTimetableStore.shared.timetable,
                                        bundledBreaks: breaks, now: now, calendar: Calendar.current)
    }

    /// Suggestions, avis, points à vérifier et preuves, lus en une fois.
    func reading(places: [Place], contractPlaceUIDs: Set<UUID> = [], now: Date = Date()) -> PlaceReading {
        let isActive: Bool = ModuleStore.isActive("place_discovery", in: defaults)
        // Un arrêt ouvert depuis « là où tu es » sans être ajouté n'a aucun passage : il ne compte pas.
        let seen: [DiscoveredPlace] = candidates.filter { (c: DiscoveredPlace) -> Bool in return c.dismissed || !c.arrivals.isEmpty }
        let input: ReadingInput = ReadingInput(candidates: isActive ? seen : [], places: snapshots(of: places), schedule: schedule(now: now),
                                               memory: kindStore.memory, contracts: contractPlaceUIDs,
                                               quarter: Int(now.timeIntervalSinceReferenceDate / 900))
        if input == lastInput { return lastReading }
        let result: PlaceReading = Self.read(input, now: now, calendar: Calendar.current)
        lastInput = input
        lastReading = result
        return result
    }

    private static func read(_ input: ReadingInput, now: Date, calendar: Calendar) -> PlaceReading {
        // Un même arrêt est jugé plusieurs fois par le regroupement : on garde l'avis.
        var own: [DiscoveredPlace: PlaceKindDecision] = [:]
        func decision(_ c: DiscoveredPlace) -> PlaceKindDecision {
            if let found = own[c] { return found }
            let made: PlaceKindDecision = PlaceKindClassifier.ownDecision(of: c, now: now, calendar: calendar, schedule: input.schedule)
            own[c] = made
            return made
        }
        let leaning: (DiscoveredPlace) -> PlaceType? = { (c: DiscoveredPlace) -> PlaceType? in return decision(c).leaning }
        let isSure: (DiscoveredPlace) -> Bool = { (c: DiscoveredPlace) -> Bool in return decision(c).isProven }

        var result: PlaceReading = PlaceReading()
        result.hint = PlaceHereRules.guess(schedule: input.schedule, now: now, calendar: calendar)
        if result.hint == .domicile && PlaceTripRules.refusedHome(input.memory.lessons, now: now) { result.hint = nil }
        result.plan = PlaceSuggestionMerge.plan(candidates: input.candidates, places: input.places, now: now, calendar: calendar,
                                                learnedDistance: input.memory.learnedMergeDistance, leaning: leaning, isSure: isSure)
        let presence: [UUID: PlaceIdentityOther] = PlaceIdentityRules.presence(candidates: input.candidates, places: input.places,
                                                                               schedule: input.schedule, now: now, calendar: calendar)
        for item in result.plan.suggestions {
            let suggestion: DiscoveredPlace = item.suggestion
            let ids: Set<UUID> = Set(suggestion.mergedIDs ?? [suggestion.id])
            let others: [PlaceIdentityOther] = presence.filter { (entry: (key: UUID, value: PlaceIdentityOther)) -> Bool in
                return !ids.contains(entry.key)
            }.map { (entry: (key: UUID, value: PlaceIdentityOther)) -> PlaceIdentityOther in return entry.value }
            result.decisions[suggestion.id] = PlaceKindClassifier.identify(
                suggestion, places: input.places, contractPlaceUIDs: input.contracts, memory: input.memory, now: now,
                calendar: calendar, schedule: input.schedule, others: others)
        }
        result.problems = PlaceSuggestionAudit.audit(places: input.places, candidates: input.candidates, now: now, calendar: calendar,
                                                     learnedDistance: input.memory.learnedMergeDistance, leaning: leaning, isSure: isSure,
                                                     schedule: input.schedule, chosenTypes: input.memory.chosenTypes(for: input.places))
        // Les arrêts d'un voyage ne demandent rien, sauf si ton planning ou tes cours y sont.
        result.plan.suggestions.removeAll { (i: PlaceSuggestionItem) -> Bool in
            let decision: PlaceKindDecision? = result.decisions[i.suggestion.id]
            let isProven: Bool = decision?.isProven == true && decision?.leaning != .domicile
            return !isProven && PlaceTripRules.isTripStop(i.suggestion, places: input.places, now: now)
        }
        // L'agrandissement a déjà sa carte : pas deux fois la même question.
        let enlarging: Set<UUID> = Set(result.plan.enlargements.map { (p: PlaceEnlargeProposal) -> UUID in return p.shape.placeID })
        result.problems.removeAll { (p: PlaceAuditProblem) -> Bool in
            if case .enlargePlace(let shape, _) = p.fix { return enlarging.contains(shape.placeID) }
            return false
        }
        return result
    }

    /// Plan complet : suggestions regroupées (deux bâtiments voisins = une seule suggestion), propositions d'agrandir un lieu existant.
    func suggestionPlan(excluding places: [Place], now: Date = Date()) -> PlaceSuggestionPlan {
        return reading(places: places, now: now).plan
    }

    func suggestions(excluding places: [Place], now: Date = Date()) -> [DiscoveredPlace] {
        return suggestionPlan(excluding: places, now: now).suggestions.map { (i: PlaceSuggestionItem) -> DiscoveredPlace in
            return i.suggestion
        }
    }

    /// Version à jour d'une suggestion (recombine ses arrêts à partir de l'historique courant).
    func current(_ suggestion: DiscoveredPlace) -> DiscoveredPlace {
        let ids: [UUID] = suggestion.mergedIDs ?? [suggestion.id]
        let members: [DiscoveredPlace] = candidates.filter { (c: DiscoveredPlace) -> Bool in return ids.contains(c.id) }
        guard let combined = PlaceSuggestionMerge.combine(members) else { return suggestion }
        return combined
    }

    /// Rayon qui couvre tous les bâtiments réunis dans la suggestion.
    func suggestedRadius(for suggestion: DiscoveredPlace) -> Double {
        let ids: [UUID] = suggestion.mergedIDs ?? [suggestion.id]
        let members: [DiscoveredPlace] = candidates.filter { (c: DiscoveredPlace) -> Bool in return ids.contains(c.id) }
        return PlaceSuggestionMerge.suggestedRadius(members: members, latitude: suggestion.latitude, longitude: suggestion.longitude)
    }

    /// Identification (type probable, question ou affirmation) d'une suggestion.
    func identification(for suggestion: DiscoveredPlace, places: [Place], contractPlaceUIDs: Set<UUID>,
                        now: Date = Date()) -> PlaceKindDecision {
        let read: PlaceReading = reading(places: places, contractPlaceUIDs: contractPlaceUIDs, now: now)
        if let known = read.decisions[suggestion.id] { return known }
        return PlaceKindClassifier.identify(suggestion, places: snapshots(of: places), contractPlaceUIDs: contractPlaceUIDs,
                                            memory: kindStore.memory, now: now, calendar: Calendar.current, schedule: schedule(now: now))
    }

    /// Refus d'une suggestion : tous ses arrêts sont ignorés, et l'app retient ce qu'elle proposait.
    /// `shownType` : type demandé par la carte quand il venait de l'heure, pas des passages.
    func dismissSuggestion(_ suggestion: DiscoveredPlace, shownType: PlaceType? = nil) {
        let ids: Set<UUID> = Set(suggestion.mergedIDs ?? [suggestion.id])
        // Ce qui était affiché, jugé avec tes autres lieux : c'est ça que tu refuses.
        let shown: PlaceKindDecision? = lastReading.decisions[suggestion.id]
        var changed: Bool = false
        for index in candidates.indices where ids.contains(candidates[index].id) && !candidates[index].dismissed {
            candidates[index].dismissed = true
            changed = true
        }
        if changed { persist() }
        let now: Date = Date()
        let calendar: Calendar = Calendar.current
        let decision: PlaceKindDecision = shown ?? PlaceKindClassifier.identify(suggestion, places: [], contractPlaceUIDs: [],
                                                                                memory: kindStore.memory, now: now, calendar: calendar,
                                                                                schedule: schedule(now: now))
        kindStore.recordRefusal(key: Self.lessonKey(suggestion), latitude: suggestion.latitude,
                                longitude: suggestion.longitude, suggested: decision.leaning ?? shownType,
                                patternKey: decision.leaning == nil ? nil : Self.lessonPattern(suggestion, decision), now: now)
    }

    /// Annule un refus ou une confirmation : les arrêts reviennent, la réponse n'apprend plus rien.
    func restore(_ suggestion: DiscoveredPlace, previousLesson: PlaceKindLesson?) {
        let ids: Set<UUID> = Set(suggestion.mergedIDs ?? [suggestion.id])
        for index in candidates.indices where ids.contains(candidates[index].id) { candidates[index].dismissed = false }
        persist()
        kindStore.restore(previousLesson, key: Self.lessonKey(suggestion))
    }

    static func lessonKey(_ suggestion: DiscoveredPlace) -> String {
        return "suggestion-" + suggestion.id.uuidString
    }

    /// Sans passage, il n'y a pas d'horaires : la réponse ne dit rien des autres lieux.
    private static func lessonPattern(_ suggestion: DiscoveredPlace, _ decision: PlaceKindDecision) -> String? {
        return suggestion.arrivals.isEmpty ? nil : decision.patternKey
    }

    /// Marque des arrêts comme traités sans rien apprendre (lieu agrandi, couvert).
    func markHandled(_ ids: [UUID]) {
        var changed: Bool = false
        for index in candidates.indices where ids.contains(candidates[index].id) && !candidates[index].dismissed {
            candidates[index].dismissed = true
            changed = true
        }
        if changed { persist() }
    }

    /// Annulation d'un agrandissement ou d'un déplacement : les arrêts redeviennent des suggestions.
    func markActive(_ ids: [UUID]) {
        for index in candidates.indices where ids.contains(candidates[index].id) { candidates[index].dismissed = false }
        persist()
    }

    /// Fusionne pour de bon les arrêts en double dans l'historique (un seul arrêt par groupe). Renvoie le nombre d'arrêts retirés.
    @discardableResult
    func consolidateDuplicates(now: Date = Date()) -> Int {
        let calendar: Calendar = Calendar.current
        let planned: SchedulePlaceContext = schedule(now: now)
        let groups: [[DiscoveredPlace]] = PlaceSuggestionMerge.group(
            candidates, learnedDistance: kindStore.memory.learnedMergeDistance,
            leaning: { (c: DiscoveredPlace) -> PlaceType? in
                return PlaceKindClassifier.leaning(of: c, now: now, calendar: calendar, schedule: planned)
            })
        var rebuilt: [DiscoveredPlace] = []
        var removed: Int = 0
        for members in groups {
            if members.count > 1, var combined = PlaceSuggestionMerge.combine(members) {
                combined.mergedIDs = nil
                combined.arrivals = Array(combined.arrivals.suffix(60))
                if let list = combined.visits { combined.visits = Array(list.suffix(60)) }
                rebuilt.append(combined)
                removed += members.count - 1
            } else {
                rebuilt.append(contentsOf: members)
            }
        }
        if removed > 0 {
            candidates = rebuilt
            persist()
        }
        return removed
    }

    // MARK: Depuis quand

    /// Chaque position que l'app reçoit déjà, sans en demander une de plus.
    func note(_ fix: PlaceFix) {
        guard ModuleStore.isActive("place_discovery", in: defaults) else { return }
        keep(PlaceStayRules.adding(fix, to: track))
    }

    /// Sortie d'un lieu enregistré.
    func noteExit(at date: Date) {
        guard ModuleStore.isActive("place_discovery", in: defaults) else { return }
        keep(PlaceStayRules.leaving(at: date, track: track))
    }

    private func keep(_ new: PlaceStayTrack) {
        guard new != track else { return }
        track = new
        guard PlaceStayRules.isWorthSaving(new, over: savedTrack), let data = try? JSONEncoder().encode(new) else { return }
        defaults.set(data, forKey: Self.trackKey)
        savedTrack = new
    }

    /// Avant la première position suivie, le journal connaît déjà la dernière sortie.
    private static func lastExit(in context: ModelContext) -> Date? {
        let kind: String = DetectionEventKind.regionExited.rawValue
        var query = FetchDescriptor<DetectionEvent>(predicate: #Predicate<DetectionEvent> { $0.kindRaw == kind }, sortBy: [SortDescriptor(\DetectionEvent.date, order: .reverse)])
        query.fetchLimit = 1
        return (try? context.fetch(query))?.first?.date
    }

    /// Dernière arrivée sans départ. Nil si un arrêt commencé plus tard est déjà fini : tu es reparti.
    func arrivalInProgress(now: Date = Date(), maxAge: TimeInterval = PlaceHereRules.arrivalMaxAge) -> PlaceArrival? {
        let recent: [PendingPlaceVisit] = pending.filter { (v: PendingPlaceVisit) -> Bool in
            let age: TimeInterval = now.timeIntervalSince(v.arrival)
            return age >= 0 && age <= maxAge
        }
        guard let last = recent.max(by: { (a: PendingPlaceVisit, b: PendingPlaceVisit) -> Bool in return a.arrival < b.arrival }) else { return nil }
        let isLater: (PlaceVisitObservation) -> Bool = { (v: PlaceVisitObservation) -> Bool in return v.arrival > last.arrival }
        let hasLeft: Bool = candidates.contains(where: { (c: DiscoveredPlace) -> Bool in return (c.visits ?? []).contains(where: isLater) })
            || known.visits.values.contains(where: { (list: [PlaceVisitObservation]) -> Bool in return list.contains(where: isLater) })
        if hasLeft { return nil }
        return PlaceArrival(latitude: last.latitude, longitude: last.longitude, accuracy: last.accuracy, date: last.arrival)
    }

    /// Depuis quand tu es dans ce lieu, quand la zone n'a pas vu l'entrée : l'arrivée livrée par iOS, sinon les positions lues.
    func seenArrival(at place: Place, now: Date) -> Date? {
        func isHere(_ latitude: Double, _ longitude: Double) -> Bool {
            return PlaceDiscoveryRules.distance(latitude, longitude, place.latitude, place.longitude) <= max(45, place.radius)
        }
        if let came = arrivalInProgress(now: now), isHere(came.latitude, came.longitude), !PlaceStayRules.outdates(came.date, track: PlaceStayRules.known(track, at: now)) { return came.date }
        // Livrée avec son départ, quand tu es déjà reparti.
        if let past = passages(at: place).last(where: { (v: PlaceVisitObservation) -> Bool in return v.arrival <= now && v.departure > now.addingTimeInterval(-15 * 60) }) { return past.arrival }
        guard let stay = track.stay, isHere(stay.latitude, stay.longitude), PlaceStayRules.clue(stay) == .about, stay.since <= now else { return nil }
        return stay.since
    }

    /// Départ de ce lieu livré après coup par iOS, pour une présence commencée avant `end` et finie après `start`.
    func seenDeparture(from place: Place, start: Date, before end: Date) -> Date? {
        let last: Date? = passages(at: place).filter { (v: PlaceVisitObservation) -> Bool in return v.departure > start && v.arrival < end && v.departure <= end }
            .map { (v: PlaceVisitObservation) -> Date in return v.departure }.max()
        // Revenu ensuite, et ce départ-là n'est pas encore livré : on ne sait pas.
        let cameBack: Bool = pending.contains { (v: PendingPlaceVisit) -> Bool in
            guard let left = last, v.arrival >= left, v.arrival < end else { return false }
            return PlaceDiscoveryRules.distance(v.latitude, v.longitude, place.latitude, place.longitude) <= max(45, place.radius)
        }
        return cameBack ? nil : last
    }

    private func passages(at place: Place) -> [PlaceVisitObservation] {
        // iOS place parfois un grand magasin à cinquante mètres de son centre : l'arrêt est alors rangé dans les suggestions.
        let near: [PlaceVisitObservation] = candidates.filter { (c: DiscoveredPlace) -> Bool in
            return PlaceDiscoveryRules.distance(c.latitude, c.longitude, place.latitude, place.longitude) <= place.radius
        }.flatMap { (c: DiscoveredPlace) -> [PlaceVisitObservation] in return c.visits ?? [] }
        return (known.observations(place.uid) + near).sorted { (a: PlaceVisitObservation, b: PlaceVisitObservation) -> Bool in return a.arrival < b.arrival }
    }

    /// Arrêt de l'endroit où tu es, pour l'ajouter ou l'ignorer comme une suggestion.
    /// Au toucher, ou pour chercher son nom dans Plans si la recherche automatique est activée.
    /// Sans passage noté, il disparaît tout seul si tu n'en fais rien.
    func stop(at here: PlaceHere) -> DiscoveredPlace {
        let active: [DiscoveredPlace] = candidates.filter { (c: DiscoveredPlace) -> Bool in return !c.dismissed }
        if let known = PlaceHereRules.nearest(here, in: active) { return known }
        let made: DiscoveredPlace = DiscoveredPlace(latitude: here.latitude, longitude: here.longitude)
        candidates.removeAll { (c: DiscoveredPlace) -> Bool in return !c.dismissed && c.arrivals.isEmpty }
        candidates.append(made)
        persist()
        return made
    }

    func observations(for candidate: DiscoveredPlace, now: Date = Date()) -> [PlaceVisitObservation] {
        PlaceDiscoveryRules.observations(candidate, now: now)
    }

    func recommendation(for candidate: DiscoveredPlace) -> PlaceRecommendation? {
        PlaceDiscoveryRules.recommendation(candidate, now: Date(), calendar: .current)
    }

    @discardableResult
    func enrich(_ candidate: DiscoveredPlace) async -> Bool {
        let current: DiscoveredPlace = self.current(candidate)
        guard candidates.contains(where: { $0.id == current.id && !$0.dismissed }) else { return false }
        if current.context != nil { return true }
        guard lookups.insert(current.id).inserted else { return false }
        defer { lookups.remove(current.id) }
        let accuracy = observations(for: current).map(\.accuracy).min() ?? 35
        let identifyVenue = recommendation(for: current)?.type != .domicile
        guard let result = await DiscoveredPlaceLookup.lookup(current, accuracy: accuracy, identifyVenue: identifyVenue),
              !Task.isCancelled,
              let index = candidates.firstIndex(where: { $0.id == current.id && !$0.dismissed }) else { return false }
        candidates[index].context = result
        persist()
        return true
    }

    func dismiss(_ id: UUID) {
        guard let index = candidates.firstIndex(where: { $0.id == id }) else { return }
        candidates[index].dismissed = true
        persist()
    }

    func restoreSuggestions() {
        for index in candidates.indices { candidates[index].dismissed = false }
        persist()
    }

    func clearHistory() {
        candidates.removeAll()
        pending.removeAll()
        known = PlaceIdentityHistory()
        defaults.removeObject(forKey: Self.knownKey)
        PlaceVenueStore.shared.clear()
        error = nil
        confirmationError = nil
        defaults.removeObject(forKey: Self.key)
        defaults.removeObject(forKey: Self.pendingKey)
        track = PlaceStayTrack()
        savedTrack = track
        defaults.removeObject(forKey: Self.trackKey)
    }

    func confirm(_ candidate: DiscoveredPlace, type: PlaceType, name: String, alsoWorksHere: Bool = false) -> Bool {
        confirmationError = nil
        confirmedPlaceUID = nil
        let shown: PlaceKindDecision? = lastReading.decisions[candidate.id]
        guard candidates.contains(where: { $0.id == candidate.id }) else {
            confirmationError = "Ce lieu n’est plus dans les suggestions."
            return false
        }
        let merged: DiscoveredPlace = current(candidate)
        let memberIDs: [UUID] = candidate.mergedIDs ?? [candidate.id]
        // Sans passage, une seule lecture de la position : la zone garde sa marge habituelle.
        let radius: Double = merged.arrivals.isEmpty ? PlaceRules.defaultRadius : suggestedRadius(for: candidate)
        let context = container.mainContext
        do {
            let places = try context.fetch(FetchDescriptor<Place>())
            let snapshots: [PlaceSnapshot] = self.snapshots(of: places)
            let assessment: PlaceOverlapAssessment = PlaceSuggestionMerge.assess(
                latitude: merged.latitude, longitude: merged.longitude, radius: radius, leaning: type,
                accuracy: PlaceSuggestionMerge.accuracy(of: merged), places: snapshots, isSure: true)
            if assessment == .covered {
                markHandled(memberIDs)
                return true
            }
            let cleaned = PlaceRules.cleanedName(name)
            // Sans nom saisi, un nom libre : jamais une erreur « nom déjà pris » que personne n'a tapé.
            let finalName = cleaned.isEmpty
                ? PlaceIdentityRules.freeName(
                    PlaceNamingRules.defaultName(type: type, found: merged.context?.name, foundType: merged.context?.category,
                                                 venues: merged.context?.nearby ?? [], employer: onlyEmployer(places, context: context)),
                    address: merged.context?.address, existing: places.map(\.name))
                : cleaned
            if let issue = PlaceRules.nameIssue(finalName, existingNames: places.map(\.name)) {
                confirmationError = issue.message
                return false
            }
            let place = Place(name: finalName, type: type, latitude: merged.latitude, longitude: merged.longitude,
                              radius: radius, address: merged.context?.address ?? "",
                              alsoWorksHere: type == .courses && alsoWorksHere)
            context.insert(place)
            do { try context.save() }
            catch {
                context.delete(place)
                confirmationError = "Le lieu n’a pas été enregistré. Réessaie."
                return false
            }
            let now: Date = Date()
            let decision: PlaceKindDecision = shown ?? PlaceKindClassifier.identify(
                merged, places: snapshots, contractPlaceUIDs: [], memory: kindStore.memory,
                now: now, calendar: Calendar.current, schedule: schedule(now: now))
            // Les passages déjà vus servent encore : nuits au domicile, présence au taf.
            for visit in observations(for: merged, now: now) { known.record(placeID: place.uid, visit: visit, now: now) }
            persistKnown()
            PlaceIconStore.shared.remember(poi: merged.context?.poi, for: place.uid)
            if type == .taf && merged.context?.category == .courses { SchedulePlaceSessions.rememberShop(place.uid, defaults: defaults) }
            confirmedPlaceUID = place.uid
            kindStore.recordChoice(key: Self.lessonKey(candidate), latitude: merged.latitude,
                                   longitude: merged.longitude, chosen: type, suggested: decision.leaning,
                                   patternKey: Self.lessonPattern(merged, decision), now: now)
            markHandled(memberIDs)
            return true
        } catch {
            confirmationError = "Lecture des lieux enregistrés impossible."
            return false
        }
    }

    /// Ton employeur, s'il n'y en a qu'un et que son lieu n'est pas déjà là.
    private func onlyEmployer(_ places: [Place], context: ModelContext) -> String? {
        if places.contains(where: { $0.type == .taf }) { return nil }
        return PlaceEmployer.name(for: nil, contracts: (try? context.fetch(FetchDescriptor<Contract>())) ?? [])
    }

    private func isKnown(_ latitude: Double, _ longitude: Double, place: Place) -> Bool {
        // The tracking zone can be wide. Its boundary doesn't identify which building was visited.
        let meters = PlaceDiscoveryRules.distance(latitude, longitude, place.latitude, place.longitude)
        return meters <= min(45, place.radius)
    }

    private func persist() {
        do { defaults.set(try JSONEncoder().encode(candidates), forKey: Self.key) }
        catch { self.error = "Enregistrement des suggestions impossible." }
    }

    private func persistKnown() {
        if let data = try? JSONEncoder().encode(known) { defaults.set(data, forKey: Self.knownKey) }
    }

    private func persistPending() {
        if pending.isEmpty {
            defaults.removeObject(forKey: Self.pendingKey)
        } else {
            do { defaults.set(try JSONEncoder().encode(pending), forKey: Self.pendingKey) }
            catch { self.error = "Enregistrement de l’arrivée impossible." }
        }
    }
}
