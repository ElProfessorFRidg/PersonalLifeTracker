import Foundation
import CoreLocation
import SwiftData
import Observation
import UIKit

/// Surveillance des lieux par régions circulaires (sections 8 et 52).
/// Tout part de `start()`, appelé depuis `PersonalLifeTrackerApp.init` : l'app peut être relancée en arrière-plan
/// par un événement de région sans qu'aucune vue n'existe.
@MainActor
@Observable
final class GeofenceService: NSObject, CLLocationManagerDelegate {

    let discovery: PlaceDiscovery

    private(set) var isMonitoring: Bool = false
    private(set) var monitoredPlaceUIDs: [UUID] = []
    private(set) var lastError: String?
    private(set) var lastEventDate: Date?

    @ObservationIgnored private let manager: CLLocationManager
    @ObservationIgnored private let container: ModelContainer
    @ObservationIgnored private let notifier: DetectionNotifier
    /// Lieux où iOS nous a trouvés déjà présents, avec l'heure : la vraie arrivée n'a pas été vue.
    @ObservationIgnored private var stateArrivals: [UUID: Set<Date>] = [:]
    /// Depuis quand tu étais dans le lieu que tu viens de quitter.
    @ObservationIgnored private var arrivalBeforeExit: Date?
    @ObservationIgnored private var engine: DetectionEngine = DetectionEngine()
    @ObservationIgnored private var started: Bool = false
    @ObservationIgnored private var isUpdatingLocation: Bool = false
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var authorizationMessage: String?
    @ObservationIgnored private var monitoringMessage: String?
    @ObservationIgnored private var lastRefreshDate: Date?
    @ObservationIgnored private var activeObserver: NSObjectProtocol?
    @ObservationIgnored private var savedMixedVisits: [UUID: OpenMixedVisit] = [:]
    private static let mixedVisitsKey = "plt.geofence.openMixedVisits"
    @ObservationIgnored private var savedDelays: OpenDetectionDelays = OpenDetectionDelays()
    private static let delaysKey = "plt.geofence.openDelays"
    private static let authorizationKey = "plt.geofence.lastAuthorization"
    private static let watchedKey = "plt.geofence.lastWatched"
    /// Vrai pendant le mode vacances : les zones restent enregistrées (reprise automatique), mais leurs événements sont ignorés.
    private var isPaused: Bool { return VacationPauseStore().isPaused(now: Date()) }
    private var lastRecheck: [String: Date] = [:]
    private var hasRunningSession: Bool {
        let running: WorkSession? = (try? SessionService(context: container.mainContext).runningSession()) ?? nil
        return running != nil
    }

    init(container: ModelContainer, notifier: DetectionNotifier, manager: CLLocationManager = CLLocationManager()) {
        self.discovery = PlaceDiscovery(container: container)
        self.container = container
        self.notifier = notifier
        self.manager = manager
        super.init()
        self.manager.delegate = self
    }

    // MARK: Démarrage

    /// Vrai si "location" figure dans UIBackgroundModes (sinon activer allowsBackgroundLocationUpdates ferait planter l'app).
    static var isBackgroundLocationDeclared: Bool {
        let modes: [String] = (Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]) ?? []
        return modes.contains("location")
    }

    func start() {
        if started {
            refreshMonitoredPlaces()
            return
        }
        started = true
        notifier.install()
        discovery.onVisit = { [weak self] in self?.refineGuess() }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        if GeofenceService.isBackgroundLocationDeclared {
            manager.allowsBackgroundLocationUpdates = true
            manager.pausesLocationUpdatesAutomatically = false
        }
        activeObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                                               object: nil, queue: OperationQueue.main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshMonitoredPlaces(checkExisting: true)
                self?.tick()
                self?.locateRunningSession()
            }
        }
        if let data = UserDefaults.standard.data(forKey: Self.mixedVisitsKey),
           let visits = try? JSONDecoder().decode([UUID: OpenMixedVisit].self, from: data) {
            savedMixedVisits = visits
            engine.restoreMixedVisits(visits, places: fetchPlaces().map(detectionPlace), now: Date())
        }
        if let data = UserDefaults.standard.data(forKey: Self.delaysKey),
           let delays = try? JSONDecoder().decode(OpenDetectionDelays.self, from: data) {
            savedDelays = delays
            let running: WorkSession? = (try? SessionService(context: container.mainContext).runningSession()) ?? nil
            engine.restoreDelays(delays, places: fetchPlaces().map(detectionPlace), runningSince: running?.startDate, now: Date())
        }
        applyAuthorization(manager.authorizationStatus, shouldLog: false)
        // Un délai repris a besoin de savoir si on est encore dans la zone.
        refreshMonitoredPlaces(checkExisting: !savedDelays.isEmpty)
        tick()
    }

    // MARK: Autorisation

    private func applyAuthorization(_ status: CLAuthorizationStatus, shouldLog: Bool) {
        var message: String? = nil
        switch status {
        case .notDetermined:
            message = "La localisation n'a pas encore été autorisée."
        case .restricted:
            message = "La localisation est restreinte sur cet iPhone."
        case .denied:
            message = "La localisation est refusée. Active-la dans les Réglages pour détecter tes arrivées."
        case .authorizedWhenInUse:
            message = "Il faut l'autorisation Toujours pour détecter quand l'app est fermée."
        case .authorizedAlways:
            message = nil
        @unknown default:
            message = "Autorisation de localisation inconnue."
        }
        authorizationMessage = message
        updateLastError()
        if status == .authorizedAlways && !isPaused && CLLocationManager.significantLocationChangeMonitoringAvailable() {
            manager.startMonitoringSignificantLocationChanges()
        } else {
            manager.stopMonitoringSignificantLocationChanges()
        }
        if shouldLog && isNew(status) {
            log(.authorizationChanged, detail: message ?? DiagnosticRules.alwaysGranted)
        }
    }

    /// iOS redonne l'autorisation à chaque lancement : seul un vrai changement va dans le journal.
    private func isNew(_ status: CLAuthorizationStatus) -> Bool {
        let defaults: UserDefaults = UserDefaults.standard
        let known: Int? = defaults.object(forKey: Self.authorizationKey) as? Int
        let current: Int = Int(status.rawValue)
        if known == current { return false }
        defaults.set(current, forKey: Self.authorizationKey)
        return known != nil && status != .notDetermined
    }

    private func updateLastError() {
        lastError = authorizationMessage ?? monitoringMessage
    }

    // MARK: Régions

    private func fetchPlaces() -> [Place] {
        let all: [Place] = (try? container.mainContext.fetch(FetchDescriptor<Place>())) ?? []
        return all.sorted { $0.createdAt < $1.createdAt }
    }

    private func fetchPlace(uid: UUID) -> Place? {
        return fetchPlaces().first { $0.uid == uid }
    }

    /// Un ancien taf, ou le tien un jour de congé, se regarde comme un magasin où tu bosses aussi : la durée d'abord, la question ensuite.
    private func detectionPlace(_ place: Place) -> DetectionPlace {
        if offWork(place) != nil { return DetectionPlace(uid: place.uid, name: place.name, type: .courses, alsoWorksHere: true) }
        return DetectionPlace(uid: place.uid, name: place.name, type: place.type, alsoWorksHere: place.alsoWorksHere)
    }

    /// En congé, ou contrat fini sans rien de confirmé ni de prévu depuis. Jamais pendant une session ici : elle doit pouvoir se fermer.
    private func offWork(_ place: Place, at now: Date = Date()) -> OffWork? {
        if place.type != .taf { return nil }
        let context: ModelContext = container.mainContext
        let running: WorkSession? = (try? SessionService(context: context).runningSession()) ?? nil
        if running?.place?.uid == place.uid { return nil }
        let contracts: [Contract] = (try? context.fetch(FetchDescriptor<Contract>())) ?? []
        let leaves: [LeaveEntry] = (try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? []
        // Le congé d'un autre job ne dit rien d'ici.
        let bosses: Set<UUID> = Set(contracts.filter { $0.placeUIDs.contains(place.uid) }.compactMap { $0.employer?.uid })
        let isLeave: Bool = leaves.contains { (l: LeaveEntry) -> Bool in
            if let own = l.employerUID, !bosses.isEmpty, !bosses.contains(own) { return false }
            return PlanningRules.leaveCovers(day: now, startDay: l.startDay, endDay: l.endDay, calendar: Calendar.current)
        }
        if isLeave { return .leave }
        return isFormerJob(place, contracts: contracts, now: now) ? .formerJob : nil
    }

    private func isFormerJob(_ place: Place, contracts: [Contract], now: Date) -> Bool {
        let context: ModelContext = container.mainContext
        let calendar: Calendar = Calendar.current
        let uid: UUID = place.uid
        let deals: [FormerJob.Deal] = contracts.map { FormerJob.Deal(end: $0.endDate, placeIDs: $0.placeUIDs) }
        guard let limit = FormerJob.over(place: uid, deals: deals, calendar: calendar), now >= limit else { return false }
        let since = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.isConfirmed && $0.startDate >= limit })
        let later = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.start >= limit })
        // Données illisibles : dans le doute, c'est toujours ton taf.
        guard let sessions = try? context.fetch(since), let shifts = try? context.fetch(later) else { return false }
        let worked: Date? = sessions.filter { $0.activity == .work && $0.place?.uid == uid }.map { $0.startDate }.max()
        let planned: Date? = shifts.filter { $0.activity == .work && ($0.placeUID == nil || $0.placeUID == uid) }.map { $0.start }.max()
        return FormerJob.isFormer(place: uid, deals: deals, lastWork: worked, lastShift: planned, now: now, calendar: calendar)
    }

    /// Réenregistre les régions : à appeler quand les lieux changent. Idempotent.
    func refreshMonitoredPlaces(checkExisting: Bool = false) {
        discovery.refresh()
        lastRefreshDate = Date()
        let status: CLAuthorizationStatus = manager.authorizationStatus
        authorizationMessage = nil
        applyAuthorization(status, shouldLog: false)
        let allowed: Bool = (status == .authorizedAlways || status == .authorizedWhenInUse)
        if !allowed {
            stopAllRegions()
            engine = DetectionEngine()
            persistOpenState()
            updateTracking()
            scheduleTick()
            isMonitoring = false
            monitoredPlaceUIDs = []
            return
        }
        if !CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) {
            monitoringMessage = "La surveillance des zones n'est pas disponible sur cet appareil."
            updateLastError()
            isMonitoring = false
            log(.monitoringFailed, detail: monitoringMessage ?? "")
            return
        }
        monitoringMessage = nil
        updateLastError()

        let places: [Place] = fetchPlaces()
        let mixedIDs = Set(places.filter { ($0.type == .courses && $0.alsoWorksHere) || offWork($0) != nil }.map(\.uid))
        for uid in engine.openMixedVisits.keys where !mixedIDs.contains(uid) {
            engine.discardMixedVisit(for: uid)
        }
        if isPaused && !hasRunningSession { engine = DetectionEngine() }
        persistOpenState()
        var candidates: [RegionCandidate] = []
        for p in places {
            candidates.append(RegionCandidate(uid: p.uid, latitude: p.latitude, longitude: p.longitude))
        }
        var refLat: Double? = nil
        var refLon: Double? = nil
        if let loc = manager.location {
            refLat = loc.coordinate.latitude
            refLon = loc.coordinate.longitude
        }
        let selected: [UUID] = RegionSelection.select(candidates, referenceLatitude: refLat, referenceLongitude: refLon)
        let selectedIDs: Set<String> = Set(selected.map { $0.uuidString })

        // Retire les régions qui ne sont plus voulues (seulement les nôtres : identifiant = UUID d'un lieu).
        var existing: [String: CLCircularRegion] = [:]
        for region in manager.monitoredRegions {
            guard let circular = region as? CLCircularRegion else { continue }
            if UUID(uuidString: circular.identifier) == nil { continue }
            if selectedIDs.contains(circular.identifier) {
                existing[circular.identifier] = circular
            } else {
                manager.stopMonitoring(for: circular)
            }
        }

        let maxRadius: Double = manager.maximumRegionMonitoringDistance
        for uid in selected {
            guard let place = places.first(where: { $0.uid == uid }) else { continue }
            var radius: Double = PlaceRules.clampRadius(place.radius)
            if maxRadius > 0 { radius = min(radius, maxRadius) }
            let center = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
            if let old = existing[uid.uuidString],
               abs(old.radius - radius) < 0.5,
               abs(old.center.latitude - center.latitude) < 0.000001,
               abs(old.center.longitude - center.longitude) < 0.000001 {
                if checkExisting { manager.requestState(for: old) }
                continue
            }
            let region = CLCircularRegion(center: center, radius: radius, identifier: uid.uuidString)
            region.notifyOnEntry = true
            region.notifyOnExit = true
            manager.startMonitoring(for: region)
        }

        let changed: Bool = Set(monitoredPlaceUIDs) != Set(selected)
        monitoredPlaceUIDs = selected
        isMonitoring = !selected.isEmpty
        if changed {
            // Même liste qu'au lancement d'avant : rien de neuf à écrire.
            let watched: String = selected.map { $0.uuidString }.sorted().joined(separator: ",")
            if UserDefaults.standard.string(forKey: Self.watchedKey) != watched {
                UserDefaults.standard.set(watched, forKey: Self.watchedKey)
                log(.monitoringStarted, detail: "\(selected.count) sur \(places.count) lieux surveillés")
            }
        }
    }

    /// Une position fraîche à l'ouverture, seulement pour savoir si la session en cours a encore un sens.
    private func locateRunningSession() {
        let status: CLAuthorizationStatus = manager.authorizationStatus
        guard status == .authorizedAlways || status == .authorizedWhenInUse, !isUpdatingLocation else { return }
        let running: WorkSession? = (try? SessionService(context: container.mainContext).runningSession()) ?? nil
        if running?.source == .gps { manager.requestLocation() }
    }

    private func stopAllRegions() {
        for region in manager.monitoredRegions {
            if let circular = region as? CLCircularRegion, UUID(uuidString: circular.identifier) != nil {
                manager.stopMonitoring(for: circular)
            }
        }
    }

    // MARK: Événements

    private func regionEntered(identifier: String, date: Date, fix: RegionFix?, fromState: Bool = false) {
        lastEventDate = date
        if isPaused { return }
        guard let uid = UUID(uuidString: identifier), let place = fetchPlace(uid: uid) else { return }
        let dp: DetectionPlace = detectionPlace(place)
        if let fix, rejectsEntry(for: place, fix: fix) {
            log(.entryRejected, place: dp, detail: "La position récente est en dehors du lieu ou indique un domicile enregistré.",
                date: date, accuracy: fix.accuracy)
            checkAgain(identifier: identifier, date: date)
            return
        }
        if !fromState && wasRemovedOnSite(uid, now: date) { return }
        if fromState {
            if wasStoppedOnSite(uid, isSchool: dp.type == .cours, now: date) { return }
            if !hasRunningSession && GeofenceService.isStillThere(dp, in: container.mainContext) { return }
            stateArrivals[uid, default: []].insert(date)
        } else {
            log(.regionEntered, place: dp, detail: "Entrée dans la zone", date: date, accuracy: fix?.accuracy)
        }
        feed(.entered(place: dp, date: date, accuracy: fix?.accuracy))
    }

    /// La position gardée par iOS était peut-être vieille : une minute après, on redemande une fois si tu y es.
    private func checkAgain(identifier: String, date: Date) {
        if let last = lastRecheck[identifier], date.timeIntervalSince(last) < 15 * 60 { return }
        lastRecheck[identifier] = date
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            guard let self, let region = self.manager.monitoredRegions.first(where: { $0.identifier == identifier }) else { return }
            self.manager.requestState(for: region)
        }
    }

    private func wasRemovedOnSite(_ uid: UUID, now: Date) -> Bool {
        if hasRunningSession { return false }
        let context: ModelContext = container.mainContext
        let from: Date = now.addingTimeInterval(-DetectionPlanning.stoppedOnSiteMemory)
        let place: UUID? = uid
        let happened = FetchDescriptor<DetectionEvent>(predicate: #Predicate<DetectionEvent> { $0.date > from && $0.placeUID == place })
        let events: [DetectionEvent] = (try? context.fetch(happened)) ?? []
        guard let start = events.filter({ $0.kind == .sessionStarted }).map({ $0.date }).max() else { return false }
        let since: Date = start.addingTimeInterval(-60)
        let kept = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate >= since })
        guard let sessions = try? context.fetch(kept), !sessions.contains(where: { $0.place?.uid == uid }) else { return false }
        let soon: Date = now.addingTimeInterval(DetectionPlanning.followTolerance)
        let next = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.start > start && $0.start <= soon })
        let upcoming: [Date] = ((try? context.fetch(next)) ?? []).filter { $0.placeUID == nil || $0.placeUID == uid }.map { $0.start }
        return DetectionPlanning.wasRemovedOnSite(deletedStart: start, stops: events.filter { $0.kind == .sessionStopped }.map { $0.date },
                                                  lastExit: events.filter { $0.kind == .regionExited && $0.date < now }.map { $0.date }.max(),
                                                  nextShift: upcoming.min(), now: now)
    }

    /// Passage déjà noté dans un lieu sans session (domicile, courses) et pas de sortie depuis : rouvrir l'app n'en est pas un autre.
    static func isStillThere(_ place: DetectionPlace, in context: ModelContext) -> Bool {
        if place.isMixedUse || place.createsSessions { return false }
        let uid: UUID? = place.uid
        let kinds: [String] = [DetectionEventKind.visitNoted.rawValue, DetectionEventKind.regionExited.rawValue]
        var query = FetchDescriptor<DetectionEvent>(predicate: #Predicate<DetectionEvent> { $0.placeUID == uid && kinds.contains($0.kindRaw) },
                                                    sortBy: [SortDescriptor(\DetectionEvent.date, order: .reverse)])
        query.fetchLimit = 1
        return (try? context.fetch(query))?.first?.kind == .visitNoted
    }

    /// Présence déjà traitée ici : session arrêtée ou supprimée à la main, et on n'est pas ressorti.
    private func wasStoppedOnSite(_ uid: UUID, isSchool: Bool, now: Date) -> Bool {
        if hasRunningSession { return false }
        let context: ModelContext = container.mainContext
        let from: Date = now.addingTimeInterval(-DetectionPlanning.stoppedOnSiteMemory)
        let ended = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate > from })
        let happened = FetchDescriptor<DetectionEvent>(predicate: #Predicate<DetectionEvent> { $0.date > from })
        let ends: [Date] = ((try? context.fetch(ended)) ?? []).filter { $0.place?.uid == uid }.compactMap { $0.endDate }
        let events: [DetectionEvent] = ((try? context.fetch(happened)) ?? []).filter { $0.placeUID == uid }
        let starts: [Date] = events.filter { $0.kind == .sessionStarted }.map { $0.date }
        let exits: [Date] = events.filter { $0.kind == .regionExited || $0.kind == .sessionStopped }.map { $0.date }
        guard let last = (ends + starts).max() else { return false }
        let soon: Date = now.addingTimeInterval(DetectionPlanning.followTolerance)
        let next = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.start > last && $0.start <= soon })
        var upcoming: [Date] = ((try? context.fetch(next)) ?? []).filter { $0.placeUID == nil || $0.placeUID == uid }.map { $0.start }
        if isSchool {
            upcoming += ClassDayReader.classes(on: now, context: context).map { $0.start }.filter { $0 > last && $0 <= soon }
        }
        return DetectionPlanning.wasStoppedOnSite(lastSession: last, lastExit: exits.max(), nextShift: upcoming.min(), now: now)
    }

    private func rejectsEntry(for place: Place, fix: RegionFix) -> Bool {
        let zone = PlaceRules.Zone(name: place.name, latitude: place.latitude, longitude: place.longitude, radius: place.radius)
        if fix.clearlyOutside(zone) { return true }
        guard place.type == .taf || place.type == .cours || (place.type == .courses && place.alsoWorksHere) else { return false }
        return fetchPlaces().contains { other in
            guard other.type == .domicile else { return false }
            let home = PlaceRules.Zone(name: other.name, latitude: other.latitude, longitude: other.longitude, radius: other.radius)
            return fix.favorsHome(home, over: zone)
        }
    }

    private func regionExited(identifier: String, date: Date, accuracy: Double?) {
        lastEventDate = date
        // Même en vacances, une session déjà en cours doit pouvoir se terminer.
        if isPaused && !hasRunningSession { return }
        guard let uid = UUID(uuidString: identifier), let place = fetchPlace(uid: uid) else { return }
        let dp: DetectionPlace = detectionPlace(place)
        // Lu avant la sortie, qui efface depuis quand tu étais là.
        arrivalBeforeExit = discovery.seenArrival(at: place, now: date)
        discovery.noteExit(at: date)
        log(.regionExited, place: dp, detail: "Sortie de la zone", date: date, accuracy: accuracy)
        feed(.exited(place: dp, date: date))
    }

    /// État « dehors » donné par iOS : oublie une arrivée restaurée dont on n'a jamais vu la fin, et ferme une session
    /// dont la sortie a été ratée, si une position récente est d'accord.
    private func regionOutside(identifier: String, date: Date) {
        guard let uid = UUID(uuidString: identifier), let place = fetchPlace(uid: uid) else { return }
        let dp: DetectionPlace = detectionPlace(place)
        let zone = PlaceRules.Zone(name: place.name, latitude: place.latitude, longitude: place.longitude, radius: place.radius)
        if let fix = recentFix(from: manager, now: Date()), fix.clearlyOutside(zone) {
            feed(.seenAway(place: dp, date: date))
        }
        guard engine.awaitsPresenceProof(for: uid) else { return }
        log(.ignoredShortVisit, place: dp, detail: "Arrivée abandonnée : l'app était fermée et tu n'es plus dans la zone", date: date)
        feed(.absenceVerified(place: dp, date: date))
    }

    func tick() {
        feed(.tick(date: Date()))
    }

    private func feed(_ input: DetectionInput) {
        let context: ModelContext = container.mainContext
        let service = SessionService(context: context)
        let running: WorkSession? = (try? service.runningSession()) ?? nil
        var runningPlace: DetectionPlace? = nil
        if let r = running, let p = r.place {
            runningPlace = detectionPlace(p)
        }
        // Seule une session démarrée par la détection se ferme sans avoir vu la sortie.
        let detected: Date? = running?.source == .gps ? running?.startDate : nil
        engine.syncRunningSession(isRunning: running != nil, place: runningPlace, detectedSince: detected,
                                  touching: detected == nil ? [] : placesTouching(running?.place))
        let decisions: [DetectionDecision] = engine.handle(input)
        apply(decisions)
        persistOpenState()
        updateTracking()
        scheduleTick()
    }

    /// Lieux dont la zone touche celle-ci, à une rue près : y entrer ne prouve pas un départ.
    private func placesTouching(_ place: Place?) -> Set<UUID> {
        guard let place = place else { return [] }
        let near: [Place] = fetchPlaces().filter { (other: Place) -> Bool in
            let meters: Double = PlaceRules.distanceMeters(latitude1: place.latitude, longitude1: place.longitude,
                                                           latitude2: other.latitude, longitude2: other.longitude)
            return meters <= place.radius + other.radius + 100
        }
        return Set(near.map { $0.uid })
    }

    /// App ouverte loin du lieu de la session en cours : iOS a raté la sortie.
    private func checkStillThere(_ fix: RegionFix) {
        let running: WorkSession? = (try? SessionService(context: container.mainContext).runningSession()) ?? nil
        guard let session = running, session.source == .gps, let place = session.place else { return }
        let zone = PlaceRules.Zone(name: place.name, latitude: place.latitude, longitude: place.longitude, radius: place.radius)
        if fix.isFarFrom(zone) { feed(.seenAway(place: detectionPlace(place), date: fix.timestamp)) }
    }

    private func persistOpenState() {
        persistMixedVisits()
        let delays: OpenDetectionDelays = engine.openDelays
        guard delays != savedDelays else { return }
        if delays.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.delaysKey)
        } else if let data = try? JSONEncoder().encode(delays) {
            UserDefaults.standard.set(data, forKey: Self.delaysKey)
        }
        savedDelays = delays
    }

    private func persistMixedVisits() {
        let visits = engine.openMixedVisits
        guard visits != savedMixedVisits else { return }
        let defaults = UserDefaults.standard
        if visits.isEmpty {
            defaults.removeObject(forKey: Self.mixedVisitsKey)
        } else if let data = try? JSONEncoder().encode(visits) {
            defaults.set(data, forKey: Self.mixedVisitsKey)
        }
        savedMixedVisits = visits
    }

    private func updateTracking() {
        manager.desiredAccuracy = engine.placesAwaitingDeparture.isEmpty
            ? kCLLocationAccuracyHundredMeters : kCLLocationAccuracyNearestTenMeters
        let status: CLAuthorizationStatus = manager.authorizationStatus
        let allowed: Bool = (status == .authorizedAlways || status == .authorizedWhenInUse)
        let wants: Bool = engine.hasPendingWork && allowed
        if wants && !isUpdatingLocation {
            manager.startUpdatingLocation()
            isUpdatingLocation = true
        } else if !wants && isUpdatingLocation {
            manager.stopUpdatingLocation()
            isUpdatingLocation = false
        }
    }

    private func scheduleTick() {
        tickTask?.cancel()
        tickTask = nil
        guard let deadline = engine.nextDeadline() else { return }
        let delay: TimeInterval = max(1, deadline.timeIntervalSinceNow + 1)
        tickTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if Task.isCancelled { return }
            self?.tick()
        }
    }

    // MARK: Application des décisions

    private func apply(_ decisions: [DetectionDecision]) {
        var touched: WorkSession? = nil
        /// Arrivée tardive ou position floue : le planning ne suffit pas à la confirmer.
        var isUncertain: Bool = false
        for decision in decisions {
            switch decision {
            case .startSession(let place, let date, let uncertain):
                touched = startSession(place: place, date: date, uncertain: uncertain)
                isUncertain = uncertain
            case .stopSession(let place, let date):
                touched = stopSession(place: place, date: date)
                isUncertain = false
            case .ignoreShortVisit(let place, let entered, let exited):
                let seconds: Int = Int(exited.timeIntervalSince(entered))
                log(.ignoredShortVisit, place: place, detail: "Passage de \(seconds) s, sous le minimum de \(Int(DetectionEngine.minimumDwellSeconds)) s", date: exited)
            case .askConfirmation(let place, let bound, let date):
                askConfirmation(place: place, bound: bound, date: date, session: touched, isUncertain: isUncertain)
            case .noteVisit(let place, let entered):
                log(.visitNoted, place: place, detail: "Arrivée observée dans la zone", date: entered)
            case .skipBecauseSessionRunning(let place, let date):
                log(.ignoredShortVisit, place: place, detail: "Ignoré : une session est déjà en cours", date: date)
            case .departureCancelled(let place, let date):
                log(.regionEntered, place: place, detail: "Retour dans la zone pendant le délai de grâce : la session continue", date: date)
            case .ignoreExitWithoutEntry(let place, let date):
                if !recoverVisit(place: place, left: date) {
                    log(.regionExited, place: place, detail: "Sortie sans entrée connue et sans session en cours : rien fait", date: date)
                }
            case .missedDeparture(let place, let elsewhere, let seenAt):
                closeMissedDeparture(place: place, elsewhere: elsewhere, seenAt: seenAt)
            case .visitEnded(let place, let entered, let exited):
                classifyDualUseVisit(place: place, entered: entered, exited: exited)
            }
        }
    }

    private func startSession(place: DetectionPlace, date: Date, uncertain: Bool) -> WorkSession? {
        let context: ModelContext = container.mainContext
        guard let model = fetchPlace(uid: place.uid) else {
            log(.monitoringFailed, place: place, detail: "Lieu introuvable au démarrage de la session", date: date)
            return nil
        }
        do {
            // Section 11 : le classeur tranche l'activité (taf donne travail, cours donne études).
            let visit = VisitContext(placeKey: model.uid.uuidString, placeType: model.type, alsoWorksHere: model.alsoWorksHere,
                                     start: date, durationSeconds: nil, plannedShifts: [])
            let result: ClassificationResult = VisitClassifier.classify(visit, habits: HabitStore.shared.model,
                                                                        now: date, calendar: Calendar.current)
            var activity: ActivityType = result.activity
            if activity == .unknown { activity = model.type.defaultActivity }
            let wasAlreadyThere: Bool = stateArrivals.removeValue(forKey: place.uid)?.contains(date) ?? false
            if !wasAlreadyThere, let session = sessionOnBreak(at: model, activity: activity, back: date, context: context),
               let left = session.endDate, try SessionService(context: context).resume(session) {
                noteBreak(in: session, place: place, left: left, back: date)
                // Rien à confirmer : l'arrivée est celle de ce matin.
                return nil
            }
            let session: WorkSession = try SessionService(context: context).start(activity: activity, place: model, now: date)
            session.source = .gps
            session.isConfirmed = false
            let missed: Date? = wasAlreadyThere ? missedStart(of: session, seenAt: date, context: context) : nil
            if let start = missed {
                session.startDate = start
                PlannedConfirmation().addGuess(session.uid)
            }
            if wasAlreadyThere { PlannedConfirmation().setOpenGuess(GuessedHour(sessionID: session.uid, isEnd: false, proposed: session.startDate, seenAt: date)) }
            try context.save()
            if missed != nil { LiveActivityService.sessionDidChange() }
            var detail: String = missed == nil ? "Session démarrée à l'heure exacte d'entrée" : "Arrivée pas vue, \(Formatting.clock(session.startDate, calendar: Calendar.current)) proposé"
            if uncertain { detail += " (précision faible, à confirmer)" }
            log(.sessionStarted, place: place, detail: detail, date: date)
            measure(model, context: context)
            return session
        } catch {
            log(.monitoringFailed, place: place, detail: "Démarrage de session impossible : \(error)", date: date)
            return nil
        }
    }

    /// La session quittée pour une sortie courte, si c'est la dernière et que tu n'as pas déjà répondu pour elle.
    private func sessionOnBreak(at place: Place, activity: ActivityType, back: Date, context: ModelContext) -> WorkSession? {
        let limit: Int = ShortExitSetting.minutes()
        let from: Date = back.addingTimeInterval(-24 * 3600)
        var query = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate > from && $0.startDate < back },
                                                 sortBy: [SortDescriptor(\WorkSession.startDate, order: .reverse)])
        query.fetchLimit = 1
        guard limit > 0, let last = try? context.fetch(query).first, let left = last.endDate, last.source == .gps,
              !last.isConfirmed || PlannedConfirmation().answeredArrivalID == last.uid, last.chosenEnd == nil, last.place?.uid == place.uid, last.activity == activity,
              !PlannedConfirmation().guessedIDs.contains(last.uid.uuidString) else { return nil }
        let planned: Date? = last.plannedSlot(in: context, leaving: activity == .education ? nil : left)?.end
        return DetectionPlanning.isBreak(left: left, back: back, plannedEnd: planned, limitMinutes: limit) ? last : nil
    }

    private func noteBreak(in session: WorkSession, place: DetectionPlace, left: Date, back: Date) {
        BreakStore.shared.addDetected(sessionUID: session.uid, start: left, end: back)
        // « Parti à midi ? » n'a plus lieu d'être.
        NotificationCoordinator.sessionAnswered(session.uid)
        LiveActivityService.sessionDidChange()
        log(.arrivalConfirmed, place: place, detail: "Retour après \(Formatting.duration(seconds: Int(back.timeIntervalSince(left)))) : pause notée, la session continue", date: back)
    }

    /// Une mesure par arrivée, prise après cinq minutes sur place : elle sert à proposer un meilleur centre et un meilleur rayon.
    private func measure(_ place: Place, context: ModelContext) {
        guard let fix = recentFix(from: manager, now: Date()), fix.accuracy <= 65 else { return }
        let meters: Double = PlaceRules.distanceMeters(latitude1: place.latitude, longitude1: place.longitude,
                                                       latitude2: fix.latitude, longitude2: fix.longitude)
        if meters > place.radius + 150 { return }
        PlaceSampleRecorder.record(placeUID: place.uid, latitude: fix.latitude, longitude: fix.longitude,
                                   horizontalAccuracy: fix.accuracy, kind: .arrival, date: fix.timestamp, in: context)
    }

    /// Déjà sur place quand iOS l'a dit : le début du créneau en cours est proposé, si rien d'autre n'a tourné depuis.
    private func missedStart(of session: WorkSession, seenAt: Date, context: ModelContext) -> Date? {
        let uid: UUID = session.uid
        let from: Date = seenAt.addingTimeInterval(-24 * 3600)
        let query = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate > from && $0.uid != uid })
        guard let others = try? context.fetch(query) else { return nil }
        return DetectionPlanning.missedStart(seenAt: seenAt, slot: session.plannedSlot(in: context), lastEnd: others.compactMap { $0.endDate }.max(),
                                             observed: session.place.flatMap { discovery.seenArrival(at: $0, now: seenAt) })
    }

    /// iOS a raté l'arrivée et n'a vu que la sortie : la journée n'est pas perdue, elle est proposée. Jamais confirmée seule.
    private func recoverVisit(place: DetectionPlace, left: Date) -> Bool {
        guard place.createsSessions, let model = fetchPlace(uid: place.uid) else { return false }
        let context: ModelContext = container.mainContext
        let from: Date = left.addingTimeInterval(-24 * 3600)
        let near = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate > from && $0.startDate < left })
        let uid: UUID? = place.uid
        let started: String = DetectionEventKind.sessionStarted.rawValue
        let happened = FetchDescriptor<DetectionEvent>(predicate: #Predicate<DetectionEvent> { $0.date > from && $0.placeUID == uid && $0.kindRaw == started })
        guard let sessions = try? context.fetch(near), let events = try? context.fetch(happened) else { return false }
        var shifts: [ShiftFact] = []
        if place.type == .taf, let facts = try? FactsBuilder.load(context: context, base: AppSettings().calculationBase) {
            let own: Set<UUID> = SchedulePlaceSessions.shiftIDs(at: model, context: context, now: left)
            shifts = facts.withoutLeaveShifts(calendar: Calendar.current).shifts.filter { $0.activity == .work && own.contains($0.id) }
        }
        guard let start = DetectionPlanning.recoveredStart(left: left, observed: arrivalBeforeExit, shifts: shifts,
                                                           sessions: sessions.map { ($0.startDate, $0.endDate) }, starts: events.map { $0.date }) else { return false }
        let session = WorkSession(activity: model.type.defaultActivity, start: start, end: left, place: model, source: .gps, isConfirmed: false)
        context.insert(session)
        guard context.saveOrReport() else {
            context.delete(session)
            return false
        }
        let memory: PlannedConfirmation = PlannedConfirmation()
        memory.addGuess(session.uid)
        memory.setOpenGuess(GuessedHour(sessionID: session.uid, isEnd: false, proposed: start, seenAt: left))
        log(.sessionStarted, place: place, detail: "Arrivée pas vue, \(Formatting.clock(start, calendar: Calendar.current)) proposé d'après ta sortie", date: start)
        LiveActivityService.sessionDidChange()
        notify(.arrival, place: place, session: session, bound: start, notice: .missed(seenAt: left), isPast: true)
        return true
    }

    /// L'heure proposée faute de mieux se corrige quand iOS livre la vraie, et la question est reposée avec elle.
    private func refineGuess() {
        let memory: PlannedConfirmation = PlannedConfirmation()
        guard let guess = memory.openGuess else { return }
        let context: ModelContext = container.mainContext
        let id: UUID = guess.sessionID
        let query = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.uid == id })
        guard let session = (try? context.fetch(query))?.first, !session.isConfirmed, let place = session.place else { return memory.setOpenGuess(nil) }
        let better: Date?
        if guess.isEnd {
            better = discovery.seenDeparture(from: place, start: session.startDate, before: guess.seenAt)
        } else {
            better = missedStart(of: session, seenAt: guess.seenAt, context: context)
        }
        guard let current = guess.isEnd ? session.endDate : session.startDate,
              let hour = DetectionPlanning.corrected(guess, current: current, better: better) else { return }
        if guess.isEnd { session.endDate = hour } else { session.startDate = hour }
        guard context.saveOrReport() else { return }
        memory.addGuess(id)
        memory.setOpenGuess(GuessedHour(sessionID: id, isEnd: guess.isEnd, proposed: hour, seenAt: guess.seenAt))
        LiveActivityService.sessionDidChange()
        let known: DetectionPlace = detectionPlace(place)
        log(guess.isEnd ? .sessionStopped : .sessionStarted, place: known, detail: "Heure livrée par iOS, proposée à la place de l'ancienne", date: hour)
        // Session finie : la question du départ suffit.
        if guess.isEnd || session.endDate == nil {
            notify(guess.isEnd ? .departure : .arrival, place: known, session: session, bound: hour, notice: .missed(seenAt: guess.seenAt), isPast: true)
        }
    }

    /// Visite terminée dans un lieu de courses où l'on travaille aussi (section 11) : classée avec sa durée réelle.
    /// Courses sûres (score au-dessus de 75) : visite notée, aucune session. Sinon une session déjà terminée est créée,
    /// non confirmée, avec le classement provisoire ou "inconnu" à confirmer.
    private func classifyDualUseVisit(place: DetectionPlace, entered: Date, exited: Date) {
        // `.taf` ici : ton ancien taf, ou un jour de congé.
        guard let model = fetchPlace(uid: place.uid), model.type == .taf || (model.type == .courses && model.alsoWorksHere) else {
            log(.monitoringFailed, place: place, detail: "Lieu introuvable pour classer la visite", date: exited)
            return
        }
        let calendar = Calendar.current
        let seconds = exited.timeIntervalSince(entered)
        guard seconds >= DetectionEngine.minimumDwellSeconds else { return }
        let off: OffWork? = model.type == .taf ? (offWork(model, at: entered) ?? .leave) : nil
        let visit = VisitContext(placeKey: model.uid.uuidString, placeType: .courses, alsoWorksHere: true,
                                 start: entered, durationSeconds: seconds,
                                 plannedShifts: off == .leave ? [] : workShifts(for: model, at: entered, calendar: calendar), off: off)
        // Tes « oui, au taf » parlent des jours où tu bossais.
        let result: ClassificationResult = VisitClassifier.classify(visit, habits: off != nil ? HabitModel() : HabitStore.shared.model,
                                                                    now: exited, calendar: calendar)
        if result.activity == .shopping && !result.needsConfirmation {
            log(.arrivalConfirmed, place: place, detail: "Visite classée courses, aucune session comptée. \(result.reason)", date: exited)
            return
        }
        let context: ModelContext = container.mainContext
        do {
            if let session = sessionOnBreak(at: model, activity: result.activity, back: entered, context: context), let left = session.endDate {
                session.endDate = exited
                try context.save()
                noteBreak(in: session, place: place, left: left, back: entered)
                return
            }
            let candidates = try context.fetch(FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate < exited }))
            if candidates.contains(where: { ($0.endDate ?? .distantFuture) > entered }) {
                log(.ignoredShortVisit, place: place, detail: "Visite non comptée : une autre session couvre déjà tout ou partie de ce créneau. \(result.reason)", date: exited)
                return
            }
            if result.needsConfirmation, let limit = PassageMemory.limit(at: model.uid, context: context, now: exited), seconds <= limit {
                log(.ignoredShortVisit, place: place, detail: "Passage de \(Int(seconds) / 60) min, pas compté, comme les autres fois", date: exited)
                return
            }
            let session = WorkSession(activity: result.activity, start: entered, end: exited, place: model,
                                      source: .gps, isConfirmed: result.level == .automatic)
            context.insert(session)
            do { try context.save() }
            catch {
                context.delete(session)
                throw error
            }
            log(.sessionStarted, place: place, detail: "Visite classée \(result.activity.title), score \(result.confidence). \(result.reason)", date: exited)
            LiveActivityService.sessionDidChange()
            if !session.isConfirmed { notify(.departure, place: place, session: session, bound: exited, notice: .question(planned: nil), isPast: true) }
        } catch {
            log(.monitoringFailed, place: place, detail: "Session de visite impossible à enregistrer : \(error)", date: exited)
        }
    }

    private func workShifts(for place: Place, at date: Date, calendar: Calendar) -> [VisitPlannedShift] {
        let from = PlanningRules.weekStart(for: date, calendar: calendar)
        let to = PlanningRules.shiftWeek(from, by: 1, calendar: calendar)
        let work = ActivityType.work.rawValue
        let descriptor = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { shift in
            shift.activityRaw == work && shift.start < to && shift.end > from
        })
        let shifts = (try? container.mainContext.fetch(descriptor)) ?? []
        let otherWorkplaces = fetchPlaces().contains { other in
            other.uid != place.uid && (other.type == .taf || (other.type == .courses && other.alsoWorksHere))
        }
        return shifts.filter { shift in
            shift.placeUID == place.uid || (shift.placeUID == nil && shift.employerUID == nil && !otherWorkplaces)
        }.map { VisitPlannedShift(start: $0.start, end: $0.end) }
    }

    private func stopSession(place: DetectionPlace, date: Date) -> WorkSession? {
        let context: ModelContext = container.mainContext
        let service = SessionService(context: context)
        guard let running = (try? service.runningSession()) ?? nil else {
            log(.monitoringFailed, place: place, detail: "Départ à enregistrer mais aucune session en cours", date: date)
            return nil
        }
        if let p = running.place, p.uid != place.uid {
            log(.monitoringFailed, place: place, detail: "La session en cours appartient à un autre lieu : non arrêtée", date: date)
            return nil
        }
        do {
            let stopped: WorkSession = try service.stop(running, now: date)
            log(.sessionStopped, place: place, detail: "Session arrêtée à l'heure exacte de sortie", date: date)
            return stopped
        } catch {
            log(.monitoringFailed, place: place, detail: "Arrêt de session impossible : \(error)", date: date)
            return nil
        }
    }

    /// La sortie n'a pas été vue : fin prévue si elle est passée, sinon l'heure où on t'a vu ailleurs. Toujours à confirmer.
    private func closeMissedDeparture(place: DetectionPlace, elsewhere: DetectionPlace?, seenAt: Date) {
        let service = SessionService(context: container.mainContext)
        guard let running = (try? service.runningSession()) ?? nil, running.place?.uid == place.uid else { return }
        let end: Date = DetectionPlanning.missedEnd(start: running.startDate, seenGoneAt: seenAt, slot: running.plannedSlot(in: container.mainContext, leaving: seenAt),
                                                   observed: running.place.flatMap { discovery.seenDeparture(from: $0, start: running.startDate, before: seenAt) })
        running.isConfirmed = false
        PlannedConfirmation().setArrival(nil)
        PlannedConfirmation().addGuess(running.uid)
        guard let stopped = try? service.stop(running, now: end) else {
            log(.monitoringFailed, place: place, detail: "Arrêt de session impossible après un départ pas vu", date: seenAt)
            return
        }
        PlannedConfirmation().setOpenGuess(GuessedHour(sessionID: stopped.uid, isEnd: true, proposed: end, seenAt: seenAt))
        let proof: String = elsewhere.map { "Tu étais à \($0.name)" } ?? "Tu étais loin de la zone"
        log(.sessionStopped, place: place, detail: "Départ pas vu. \(proof), la fin est à confirmer", date: end)
        notify(.departure, place: place, session: stopped, bound: end, notice: .missed(seenAt: seenAt))
    }

    /// Une arrivée ou un départ détecté : comme prévu au planning, il se confirme tout seul. Sinon la question est posée.
    private func askConfirmation(place: DetectionPlace, bound: DetectionBound, date: Date, session: WorkSession?, isUncertain: Bool) {
        guard let session = session else { return }
        // App en arrière-plan : un changement de dernière minute au Calendrier compte aussi.
        CalendarPlanningSync.run(context: container.mainContext)
        let slot: ShiftFact? = session.plannedSlot(in: container.mainContext, leaving: bound == .departure ? date : nil)
        let memory: PlannedConfirmation = PlannedConfirmation()
        // Une heure proposée par l'app attend ta réponse : le planning ne peut pas se confirmer lui-même.
        let isOpenGuess: Bool = !session.isConfirmed && memory.guessedIDs.contains(session.uid.uuidString)
        switch bound {
        case .arrival where session.startDate < date:
            memory.setArrival(nil)
            notify(.arrival, place: place, session: session, bound: session.startDate, notice: .missed(seenAt: date))
        case .arrival:
            let follows: Bool = memory.isEnabled && !isUncertain && slot.map { DetectionPlanning.arrives(date, for: $0) } ?? false
            memory.setArrival(follows ? session.uid : nil)
            guard follows, let planned = slot else {
                // Revenu du midi : le départ dira si la journée suit le planning.
                if let day = slot, memory.isEnabled, !isUncertain, !morning(of: session, slot: day).isEmpty { return }
                // Tu passes souvent ici hors planning : la question attend ton départ.
                if slot == nil && !isUncertain && PassageMemory.hasPlanning(at: place.uid, around: date, context: container.mainContext)
                    && PassageMemory.limit(at: place.uid, context: container.mainContext, now: date) != nil { return }
                notify(.arrival, place: place, session: session, bound: date, notice: .question(planned: slot?.start))
                return
            }
            confirmAsPlanned(session, slot: planned, place: place, date: date)
            notify(.arrival, place: place, session: session, bound: date, notice: .asPlanned(start: date, end: nil, planned: planned.start))
        case .departure:
            let wasPlanned: Bool = memory.arrivalID == session.uid
            memory.setArrival(nil)
            let follows: Bool = memory.isEnabled && !isOpenGuess && slot.map { DetectionPlanning.follows(start: session.startDate, end: date, slot: $0) } ?? false
            // Dix minutes dans ton magasin un jour sans créneau : des courses, pas une question.
            if !isOpenGuess, !session.isConfirmed, SchedulePlaceSessions.sortErrands(context: container.mainContext, defaults: UserDefaults.standard, now: date).contains(session.uid) {
                LiveActivityService.sessionDidChange()
                return
            }
            if let day = slot, memory.isEnabled, !isOpenGuess, confirmDay(session, slot: day, place: place, left: date) { return }
            guard follows, let planned = slot else {
                if slot == nil && !isOpenGuess && dropPassage(session, place: place, left: date) { return }
                // L'arrivée s'était confirmée toute seule : le départ ne suit pas, la session redevient une question.
                if wasPlanned {
                    session.isConfirmed = false
                    container.mainContext.saveOrReport()
                }
                notify(.departure, place: place, session: session, bound: date, notice: .question(planned: slot?.end))
                return
            }
            confirmAsPlanned(session, slot: planned, place: place, date: date)
            notify(.departure, place: place, session: session, bound: date,
                   notice: .asPlanned(start: session.startDate, end: date, planned: planned.end))
        }
    }

    /// Les morceaux d'avant du même créneau, au même endroit : ce matin, avant une longue pause.
    private func morning(of session: WorkSession, slot: ShiftFact) -> [WorkSession] {
        guard let place = session.place?.uid else { return [] }
        let from: Date = slot.start.addingTimeInterval(-DetectionPlanning.earlyLimit)
        let to: Date = session.startDate
        let uid: UUID = session.uid
        let query = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate >= from && $0.startDate < to && $0.uid != uid },
                                                 sortBy: [SortDescriptor(\WorkSession.startDate)])
        let guessed: [String] = PlannedConfirmation().guessedIDs
        let parts: [WorkSession] = ((try? container.mainContext.fetch(query)) ?? []).filter { (s: WorkSession) -> Bool in
            s.place?.uid == place && s.activity == session.activity && s.source == .gps && s.endDate != nil && !guessed.contains(s.uid.uuidString)
        }
        guard let last = parts.last?.endDate, to.timeIntervalSince(last) <= DetectionPlanning.longestLunch else { return [] }
        return parts
    }

    /// Parti manger plus longtemps que d'habitude : le matin et l'après-midi suivent ensemble le créneau, les deux se confirment.
    private func confirmDay(_ session: WorkSession, slot: ShiftFact, place: DetectionPlace, left: Date) -> Bool {
        let parts: [WorkSession] = morning(of: session, slot: slot) + [session]
        let spans: [DateInterval] = parts.compactMap { (s: WorkSession) -> DateInterval? in s.endDate.map { DateInterval(start: s.startDate, end: max($0, s.startDate)) } }
        guard spans.count == parts.count, DetectionPlanning.followsTogether(spans, slot: slot), let first = parts.first else { return false }
        for part in parts where !part.isConfirmed { confirmAsPlanned(part, slot: slot, place: place, date: left) }
        notify(.departure, place: place, session: session, bound: left, notice: .asPlanned(start: first.startDate, end: left, planned: slot.end))
        return true
    }

    /// Un passage comme ceux que tu as déjà retirés : rien n'est compté ni demandé, le journal le garde.
    private func dropPassage(_ session: WorkSession, place: DetectionPlace, left: Date) -> Bool {
        let seconds: TimeInterval = left.timeIntervalSince(session.startDate)
        guard !session.isConfirmed, PassageMemory.hasPlanning(at: place.uid, around: left, context: container.mainContext),
              let limit = PassageMemory.limit(at: place.uid, context: container.mainContext, now: left), seconds <= limit else { return false }
        SessionControls.delete(session, context: container.mainContext, undo: nil)
        log(.ignoredShortVisit, place: place, detail: "Passage de \(Int(seconds) / 60) min, pas compté, comme les autres fois", date: left)
        return true
    }

    /// Les heures détectées restent telles quelles. Le planning tranche seulement une heure en zone de doute.
    private func confirmAsPlanned(_ session: WorkSession, slot: ShiftFact, place: DetectionPlace, date: Date) {
        let base: CalculationBase = AppSettings().calculationBase
        session.confirm(asPlanned: slot, base: base)
        // La question de l'arrivée, restée sans réponse, n'a plus lieu d'être.
        NotificationCoordinator.sessionAnswered(session.uid)
        container.mainContext.saveOrReport()
        log(session.endDate == nil ? .arrivalConfirmed : .departureConfirmed, place: place, detail: "\(DataTrustRules.plannedDetail) (session \(session.uid.uuidString))", date: date)
        LiveActivityService.sessionDidChange()
    }

    private func notify(_ kind: DetectionNotificationKind, place: DetectionPlace, session: WorkSession, bound: Date, notice: DetectionNotice, isPast: Bool = false) {
        let outcome: DetectionNotifyOutcome = notifier.notify(kind: kind, sessionUID: session.uid, placeName: place.name,
                                                              placeType: place.type, bound: bound, notice: notice, isPast: isPast)
        switch outcome {
        case .queued(let body):
            log(.notificationSent, place: place, detail: body, date: Date())
        case .skipped(let reason):
            log(.notificationSent, place: place, detail: "Non envoyée : \(reason). La session reste à confirmer dans l'app.", date: Date())
        }
    }

    // MARK: Journal

    private func log(_ kind: DetectionEventKind, place: DetectionPlace? = nil, detail: String,
                     date: Date = Date(), accuracy: Double? = nil) {
        let context: ModelContext = container.mainContext
        let event = DetectionEvent(kind: kind, date: date, placeName: place?.name, placeUID: place?.uid,
                                   detail: detail, accuracyMeters: accuracy)
        context.insert(event)
        context.saveOrReport()
    }

    // MARK: Autres événements CoreLocation (côté acteur principal)

    private func handleMonitoringFailure(identifier: String?, message: String) {
        monitoringMessage = "Surveillance en erreur : \(message)"
        updateLastError()
        log(.monitoringFailed, detail: "\(identifier ?? "zone") : \(message)")
    }

    private func handleLocationUpdate(date: Date, fix: RegionFix?) {
        if let fix {
            for place in engine.placesAwaitingDeparture {
                guard let model = fetchPlace(uid: place.uid) else { continue }
                let zone = PlaceRules.Zone(name: model.name, latitude: model.latitude,
                                           longitude: model.longitude, radius: model.radius)
                if fix.clearlyInside(zone), !rejectsEntry(for: model, fix: fix) {
                    feed(.presenceVerified(place: place, date: fix.timestamp))
                }
            }
        }
        if let fix { checkStillThere(fix) }
        feed(.tick(date: date))
        let total: Int = fetchPlaces().count
        if total > RegionSelection.maxRegions {
            let last: Date = lastRefreshDate ?? Date.distantPast
            if date.timeIntervalSince(last) > 15 * 60 {
                refreshMonitoredPlaces()
            }
        }
    }

    // MARK: CLLocationManagerDelegate (hors acteur principal : on récupère des valeurs simples puis on y revient)

    nonisolated private func recentFix(from manager: CLLocationManager, now: Date) -> RegionFix? {
        guard let location = manager.location else { return nil }
        let fix = RegionFix(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
                            accuracy: location.horizontalAccuracy, timestamp: location.timestamp)
        return fix.isRecent(at: now) ? fix : nil
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didStartMonitoringFor region: CLRegion) {
        manager.requestState(for: region)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        let identifier: String = region.identifier
        let now: Date = Date()
        let fix = recentFix(from: manager, now: now)
        Task { @MainActor [weak self] in
            self?.regionEntered(identifier: identifier, date: now, fix: fix)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        let identifier: String = region.identifier
        let now: Date = Date()
        let accuracy = recentFix(from: manager, now: now)?.accuracy
        Task { @MainActor [weak self] in
            self?.regionExited(identifier: identifier, date: now, accuracy: accuracy)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        let identifier: String = region.identifier
        let now: Date = Date()
        if state == .outside {
            // Si l'app vient d'être relancée par une sortie de zone, l'événement de sortie (avec son heure) doit passer d'abord.
            Task { @MainActor [weak self] in
                // iOS répond : la surveillance est vivante, même sans passage depuis des jours.
                self?.lastEventDate = now
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                self?.regionOutside(identifier: identifier, date: now)
            }
            return
        }
        guard state == .inside else { return }
        let fix = recentFix(from: manager, now: now)
        Task { @MainActor [weak self] in
            self?.regionEntered(identifier: identifier, date: now, fix: fix, fromState: true)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        let identifier: String? = region?.identifier
        let message: String = error.localizedDescription
        Task { @MainActor [weak self] in
            self?.handleMonitoringFailure(identifier: identifier, message: message)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message: String = error.localizedDescription
        var transient: Bool = false
        if let clError = error as? CLError, clError.code == CLError.Code.locationUnknown { transient = true }
        let isTransient: Bool = transient
        Task { @MainActor [weak self] in
            if !isTransient {
                self?.handleMonitoringFailure(identifier: nil, message: message)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let now: Date = Date()
        let fix = recentFix(from: manager, now: now)
        let read: PlaceFix? = locations.last.map { (l: CLLocation) -> PlaceFix in
            return PlaceFix(latitude: l.coordinate.latitude, longitude: l.coordinate.longitude, accuracy: l.horizontalAccuracy,
                            speed: l.speed, date: l.timestamp)
        }
        Task { @MainActor [weak self] in
            if let read { self?.discovery.note(read) }
            self?.handleLocationUpdate(date: now, fix: fix)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status: CLAuthorizationStatus = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            self.applyAuthorization(status, shouldLog: true)
            self.refreshMonitoredPlaces()
        }
    }
}
