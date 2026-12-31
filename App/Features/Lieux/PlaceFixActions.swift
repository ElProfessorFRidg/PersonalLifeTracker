import Foundation
import SwiftData

/// Applique sur SwiftData les corrections décidées par les règles pures (fusion de lieux, agrandissement, type, zones).
/// Chaque action est annulable via UndoCenter quand il existe.
@MainActor
enum PlaceFixActions {

    /// Fusionne les lieux : le lieu conservé reprend toutes les sessions (et les contrats, passages détectés des autres).
    /// Renvoie le lieu conservé, nil si le plan est impossible.
    @discardableResult
    static func merge(placeIDs: [UUID], context: ModelContext, undo: UndoCenter?, geofence: GeofenceService?) -> Place? {
        let all: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
        let chosen: [Place] = all.filter { (p: Place) -> Bool in return placeIDs.contains(p.uid) }
        let snapshots: [PlaceSnapshot] = chosen.map { (p: Place) -> PlaceSnapshot in return p.snapshot }
        guard let plan = PlaceMerge.plan(snapshots),
              let keeper = chosen.first(where: { (p: Place) -> Bool in return p.uid == plan.keeperID }) else { return nil }
        let removed: [Place] = chosen.filter { (p: Place) -> Bool in return p.uid != plan.keeperID }
        let removedUIDs: [UUID] = removed.map { (p: Place) -> UUID in return p.uid }
        let removedCopies: [ExportedPlace] = removed.map { (p: Place) -> ExportedPlace in return UndoSnapshots.exportedPlace(p) }
        let before: (latitude: Double, longitude: Double, radius: Double, alsoWorks: Bool) =
            (keeper.latitude, keeper.longitude, keeper.radius, keeper.alsoWorksHere)
        let keeperUID: UUID = keeper.uid

        var movedSessions: [(session: UUID, place: UUID)] = []
        for place in removed {
            let sessions: [WorkSession] = Array(place.sessions)
            for session in sessions {
                movedSessions.append((session: session.uid, place: place.uid))
                session.place = keeper
            }
        }
        var oldContracts: [(contract: UUID, uids: [UUID])] = []
        let contracts: [Contract] = (try? context.fetch(FetchDescriptor<Contract>())) ?? []
        for contract in contracts where contract.placeUIDs.contains(where: { (u: UUID) -> Bool in return removedUIDs.contains(u) }) {
            oldContracts.append((contract: contract.uid, uids: contract.placeUIDs))
            var updated: [UUID] = []
            for uid in contract.placeUIDs {
                let mapped: UUID = removedUIDs.contains(uid) ? keeperUID : uid
                if !updated.contains(mapped) { updated.append(mapped) }
            }
            contract.placeUIDs = updated
        }
        var oldEvents: [(event: UUID, place: UUID)] = []
        let events: [DetectionEvent] = (try? context.fetch(FetchDescriptor<DetectionEvent>())) ?? []
        for event in events {
            if let uid = event.placeUID, removedUIDs.contains(uid) {
                oldEvents.append((event: event.uid, place: uid))
                event.placeUID = keeperUID
                event.placeName = keeper.name
            }
        }
        let shiftHomes: [UUID: UUID] = moveShifts(from: removedUIDs, to: keeperUID, context: context)
        let travelBefore: TravelSettings = TravelSettingsStore.shared.settings
        TravelSettingsStore.shared.update { $0.merge(removedUIDs, into: keeperUID) }
        keeper.latitude = plan.latitude
        keeper.longitude = plan.longitude
        keeper.radius = plan.radius
        keeper.alsoWorksHere = plan.alsoWorksHere
        for place in removed { context.delete(place) }
        context.saveOrReport()
        PlaceKindStore.shared.recordMerge(gap: plan.largestGap)
        geofence?.refreshMonitoredPlaces()

        let keeperName: String = keeper.name
        let service: GeofenceService? = geofence
        undo?.register(message: "Lieux fusionnés dans « \(keeperName) »") {
            for copy in removedCopies {
                try? UndoSnapshots.restorePlace(copy, sessions: [], context: context)
            }
            let places: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
            if let found = places.first(where: { (p: Place) -> Bool in return p.uid == keeperUID }) {
                found.latitude = before.latitude
                found.longitude = before.longitude
                found.radius = before.radius
                found.alsoWorksHere = before.alsoWorks
            }
            let sessions: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>())) ?? []
            for moved in movedSessions {
                if let session = sessions.first(where: { (s: WorkSession) -> Bool in return s.uid == moved.session }),
                   let target = places.first(where: { (p: Place) -> Bool in return p.uid == moved.place }) {
                    session.place = target
                }
            }
            let allContracts: [Contract] = (try? context.fetch(FetchDescriptor<Contract>())) ?? []
            for old in oldContracts {
                if let contract = allContracts.first(where: { (c: Contract) -> Bool in return c.uid == old.contract }) {
                    contract.placeUIDs = old.uids
                }
            }
            let allEvents: [DetectionEvent] = (try? context.fetch(FetchDescriptor<DetectionEvent>())) ?? []
            for old in oldEvents {
                if let event = allEvents.first(where: { (e: DetectionEvent) -> Bool in return e.uid == old.event }) {
                    event.placeUID = old.place
                }
            }
            putBack(shiftHomes, context: context)
            TravelSettingsStore.shared.update { $0 = travelBefore }
            context.saveOrReport()
            Task { @MainActor in service?.refreshMonitoredPlaces() }
        }
        return keeper
    }

    /// Supprime un lieu. Le contrat et le planning l'oublient aussi : un lieu qui n'existe plus ne doit bloquer ni ta paie ni tes trajets.
    static func delete(_ place: Place, context: ModelContext, undo: UndoCenter?) {
        let uid: UUID = place.uid
        let name: String = place.name
        let copy: ExportedPlace = UndoSnapshots.exportedPlace(place)
        let sessions: [ExportedSession] = place.sessions.map { UndoSnapshots.exportedSession($0) }
        let contracts: [Contract] = ((try? context.fetch(FetchDescriptor<Contract>())) ?? []).filter { $0.placeUIDs.contains(uid) }
        let before: [UUID: [UUID]] = Dictionary(contracts.map { ($0.uid, $0.placeUIDs) }, uniquingKeysWith: { (a: [UUID], _: [UUID]) in a })
        for contract in contracts { contract.placeUIDs = contract.placeUIDs.filter { $0 != uid } }
        let shifts: [UUID: UUID] = moveShifts(from: [uid], to: nil, context: context)
        PlaceSampleRecorder.removeSamples(placeUID: uid, in: context)
        context.delete(place)
        context.saveOrReport()
        undo?.register(message: "Lieu supprimé : \(name)") {
            try? UndoSnapshots.restorePlace(copy, sessions: sessions, context: context)
            for contract in (try? context.fetch(FetchDescriptor<Contract>())) ?? [] {
                if let uids = before[contract.uid] { contract.placeUIDs = uids }
            }
            putBack(shifts, context: context)
            context.saveOrReport()
        }
    }

    /// Les créneaux de ces lieux passent à un autre, ou à aucun. Renvoie leur lieu d'avant.
    private static func moveShifts(from old: [UUID], to new: UUID?, context: ModelContext) -> [UUID: UUID] {
        var before: [UUID: UUID] = [:]
        for shift in (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? [] {
            guard let uid = shift.placeUID, old.contains(uid) else { continue }
            before[shift.uid] = uid
            shift.placeUID = new
        }
        return before
    }

    private static func putBack(_ places: [UUID: UUID], context: ModelContext) {
        if places.isEmpty { return }
        for shift in (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? [] {
            if let uid = places[shift.uid] { shift.placeUID = uid }
        }
    }

    /// Le journal suit : les anciens passages portent le nouveau nom.
    static func rename(_ place: Place, to name: String, context: ModelContext, undo: UndoCenter?) {
        let uid: UUID = place.uid
        let before: String = place.name
        setName(PlaceRules.cleanedName(name), of: uid, context: context)
        undo?.register(message: "Lieu renommé : \(place.name)") { setName(before, of: uid, context: context) }
    }

    private static func setName(_ name: String, of uid: UUID, context: ModelContext) {
        let places: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
        guard let place = places.first(where: { (p: Place) -> Bool in return p.uid == uid }) else { return }
        place.name = name
        let wanted: UUID? = uid
        let events: [DetectionEvent] = (try? context.fetch(FetchDescriptor<DetectionEvent>(predicate: #Predicate<DetectionEvent> { $0.placeUID == wanted }))) ?? []
        for event in events { event.placeName = name }
        context.saveOrReport()
    }

    // MARK: Suggestions

    /// Enregistre une suggestion. « Annuler » retire le lieu, fait revenir la suggestion et oublie la réponse.
    @discardableResult
    static func confirm(_ candidate: DiscoveredPlace, type: PlaceType, name: String = "", alsoWorksHere: Bool = false,
                        context: ModelContext, undo: UndoCenter?, geofence: GeofenceService?, discovery: PlaceDiscovery) -> Bool {
        let previous: PlaceKindLesson? = discovery.kindStore.lesson(PlaceDiscovery.lessonKey(candidate))
        guard discovery.confirm(candidate, type: type, name: name, alsoWorksHere: alsoWorksHere) else { return false }
        guard let uid = discovery.confirmedPlaceUID else { return true }
        let isWork: Bool = type == .taf || (type == .courses && alsoWorksHere)
        let contractUID: UUID? = isWork ? linkOnlyContract(to: uid, context: context) : nil
        geofence?.refreshMonitoredPlaces()
        let places: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
        let saved: String = places.first(where: { (p: Place) -> Bool in return p.uid == uid })?.name ?? type.title
        undo?.register(message: "Lieu ajouté : \(saved)") {
            let all: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
            if let found = all.first(where: { (p: Place) -> Bool in return p.uid == uid }) { context.delete(found) }
            if let linked = contractUID {
                let contracts: [Contract] = (try? context.fetch(FetchDescriptor<Contract>())) ?? []
                for contract in contracts where contract.uid == linked { contract.placeUIDs.removeAll { (u: UUID) -> Bool in return u == uid } }
            }
            context.saveOrReport()
            Task { @MainActor in
                discovery.restore(candidate, previousLesson: previous)
                geofence?.refreshMonitoredPlaces()
            }
        }
        return true
    }

    /// Un seul contrat en cours, sans lieu : c'est forcément celui-là.
    private static func linkOnlyContract(to placeUID: UUID, context: ModelContext) -> UUID? {
        let now: Date = Date()
        let contracts: [Contract] = (try? context.fetch(FetchDescriptor<Contract>())) ?? []
        let running: [Contract] = contracts.filter { (c: Contract) -> Bool in return (c.endDate ?? Date.distantFuture) >= now }
        guard running.count == 1, let contract = running.first, contract.placeUIDs.isEmpty else { return nil }
        contract.placeUIDs = [placeUID]
        context.saveOrReport()
        return contract.uid
    }

    /// Ignore une suggestion. « Annuler » la fait revenir.
    static func ignore(_ candidate: DiscoveredPlace, shownType: PlaceType? = nil, discovery: PlaceDiscovery, undo: UndoCenter?) {
        let previous: PlaceKindLesson? = discovery.kindStore.lesson(PlaceDiscovery.lessonKey(candidate))
        discovery.dismissSuggestion(candidate, shownType: shownType)
        undo?.register(message: "Lieu ignoré") {
            Task { @MainActor in discovery.restore(candidate, previousLesson: previous) }
        }
    }

    /// Ajoute au planning les heures faites sans créneau, et confirme la session.
    private static func addShift(sessionID: UUID, context: ModelContext, undo: UndoCenter?) {
        let sessions: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>())) ?? []
        guard let session = sessions.first(where: { (s: WorkSession) -> Bool in return s.uid == sessionID }), let end = session.endDate else { return }
        let contracts: [Contract] = (try? context.fetch(FetchDescriptor<Contract>())) ?? []
        let placeUID: UUID? = session.place?.uid
        let employers: [UUID] = contracts.filter { (c: Contract) -> Bool in
            guard let uid = placeUID else { return false }
            return c.placeUIDs.contains(uid)
        }.compactMap { (c: Contract) -> UUID? in return c.employer?.uid }
        let shift: PlannedShift = PlannedShift(start: SchedulePlaceReviewRules.rounded(session.startDate), end: SchedulePlaceReviewRules.rounded(end),
                                               activity: .work, placeUID: placeUID, employerUID: Set(employers).count == 1 ? employers.first : nil)
        let shiftUID: UUID = shift.uid
        let wasConfirmed: Bool = session.isConfirmed
        context.insert(shift)
        session.isConfirmed = true
        context.saveOrReport()
        NotificationCoordinator.sessionAnswered(sessionID)
        undo?.register(message: "Créneau ajouté") {
            let shifts: [PlannedShift] = (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []
            for item in shifts where item.uid == shiftUID { context.delete(item) }
            let all: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>())) ?? []
            if let back = all.first(where: { (s: WorkSession) -> Bool in return s.uid == sessionID }) { back.isConfirmed = wasConfirmed }
            context.saveOrReport()
        }
    }

    /// Applique un correctif de l'audit. Les cas qui touchent l'historique de découverte passent par `discovery`.
    static func apply(_ fix: PlaceAuditFix, context: ModelContext, undo: UndoCenter?,
                      geofence: GeofenceService) {
        switch fix {
        case .mergePlaces(let ids):
            merge(placeIDs: ids, context: context, undo: undo, geofence: geofence)
        case .consolidateSuggestions:
            geofence.discovery.consolidateDuplicates()
        case .addShift(let sessionID):
            addShift(sessionID: sessionID, context: context, undo: undo)
        case .enlargePlace(let shape, let candidateIDs), .movePlace(let shape, let candidateIDs):
            let places: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
            guard let place = places.first(where: { (p: Place) -> Bool in return p.uid == shape.placeID }) else { return }
            let before: (latitude: Double, longitude: Double, radius: Double) = (place.latitude, place.longitude, place.radius)
            let uid: UUID = place.uid
            place.latitude = shape.latitude
            place.longitude = shape.longitude
            place.radius = PlaceRules.clampRadius(shape.radius)
            context.saveOrReport()
            geofence.discovery.markHandled(candidateIDs)
            geofence.refreshMonitoredPlaces()
            var verb: String = "agrandi"
            if case .movePlace = fix { verb = "déplacé" }
            undo?.register(message: "Lieu \(verb) : \(shape.placeName)") {
                let all: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
                if let found = all.first(where: { (p: Place) -> Bool in return p.uid == uid }) {
                    found.latitude = before.latitude
                    found.longitude = before.longitude
                    found.radius = before.radius
                    context.saveOrReport()
                }
                Task { @MainActor in
                    geofence.discovery.markActive(candidateIDs)
                    geofence.refreshMonitoredPlaces()
                }
            }
        case .changeType(let placeID, let newType):
            let places: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
            guard let place = places.first(where: { (p: Place) -> Bool in return p.uid == placeID }) else { return }
            let previous: PlaceType = place.type
            let previousAlso: Bool = place.alsoWorksHere
            place.type = newType
            if newType != .courses { place.alsoWorksHere = false }
            context.saveOrReport()
            let lessonKey: String = "place-" + place.uid.uuidString
            let previousLesson: PlaceKindLesson? = PlaceKindStore.shared.lesson(lessonKey)
            PlaceKindStore.shared.recordChoice(key: lessonKey, latitude: place.latitude,
                                               longitude: place.longitude, chosen: newType, suggested: previous,
                                               patternKey: nil)
            geofence.refreshMonitoredPlaces()
            let name: String = place.name
            undo?.register(message: "Type changé : \(name)") {
                let all: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
                if let found = all.first(where: { (p: Place) -> Bool in return p.uid == placeID }) {
                    found.type = previous
                    found.alsoWorksHere = previousAlso
                    context.saveOrReport()
                }
                PlaceKindStore.shared.restore(previousLesson, key: lessonKey)
                Task { @MainActor in geofence.refreshMonitoredPlaces() }
            }
        case .shrinkZones(let changes):
            let places: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
            var previous: [(uid: UUID, radius: Double)] = []
            for change in changes {
                if let place = places.first(where: { (p: Place) -> Bool in return p.uid == change.placeID }) {
                    previous.append((uid: place.uid, radius: place.radius))
                    place.radius = PlaceRules.clampRadius(change.radius)
                }
            }
            context.saveOrReport()
            geofence.refreshMonitoredPlaces()
            undo?.register(message: "Zones réduites") {
                let all: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
                for old in previous {
                    if let found = all.first(where: { (p: Place) -> Bool in return p.uid == old.uid }) { found.radius = old.radius }
                }
                context.saveOrReport()
                Task { @MainActor in geofence.refreshMonitoredPlaces() }
            }
        }
    }
}

/// Problèmes de l'audit que l'utilisateur a choisi d'ignorer (UserDefaults, identifiants stables).
enum PlaceAuditIgnore {
    static let key: String = "plt.placeaudit.ignored"

    static func load(defaults: UserDefaults = UserDefaults.standard) -> Set<String> {
        return Set(defaults.stringArray(forKey: key) ?? [])
    }

    static func save(_ ids: Set<String>, defaults: UserDefaults = UserDefaults.standard) {
        defaults.set(Array(ids).sorted(), forKey: key)
    }
}
