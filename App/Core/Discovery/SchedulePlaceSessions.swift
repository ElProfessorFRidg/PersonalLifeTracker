import Foundation
import SwiftData

/// Sessions détectées au taf en dehors de tout créneau : des courses dans son magasin, ou des heures à ajouter au planning.
/// Aucun horodatage n'est modifié. La confirmation de ce qui suit le planning se fait à la détection.
@MainActor
enum SchedulePlaceSessions {
    /// Lieux de taf que Plans décrit comme un commerce. Le préfixe tient cette liste hors des sauvegardes.
    static let shopsKey: String = "plt.discovery.stops.shops.v1"

    private struct Work {
        let places: Set<UUID>
        let shifts: [SchedulePlaceShift]
        let employerPlaces: [UUID: Set<UUID>]
    }

    private static func isWorkplace(_ place: Place) -> Bool {
        return place.type == .taf || (place.type == .courses && place.alsoWorksHere)
    }

    private static func work(_ context: ModelContext, now: Date) -> Work {
        let places: [Place] = (try? context.fetch(FetchDescriptor<Place>())) ?? []
        let workplaces: Set<UUID> = Set(places.filter { (p: Place) -> Bool in return isWorkplace(p) }.map { (p: Place) -> UUID in return p.uid })
        let from: Date = now.addingTimeInterval(-21 * 86400)
        let to: Date = now.addingTimeInterval(8 * 86400)
        let descriptor: FetchDescriptor<PlannedShift> = FetchDescriptor<PlannedShift>(
            predicate: #Predicate<PlannedShift> { (s: PlannedShift) -> Bool in return s.end > from && s.start < to })
        let shifts: [PlannedShift] = (try? context.fetch(descriptor)) ?? []
        var employerPlaces: [UUID: Set<UUID>] = [:]
        let contracts: [Contract] = (try? context.fetch(FetchDescriptor<Contract>())) ?? []
        for contract in contracts {
            guard let employer = contract.employer?.uid, !contract.placeUIDs.isEmpty else { continue }
            employerPlaces[employer, default: []].formUnion(contract.placeUIDs)
        }
        let planned: [SchedulePlaceShift] = shifts.filter { (s: PlannedShift) -> Bool in return s.activity == .work }
            .map { (s: PlannedShift) -> SchedulePlaceShift in
                return SchedulePlaceShift(id: s.uid, start: s.start, end: s.end, placeUID: s.placeUID, employerUID: s.employerUID)
            }
        return Work(places: workplaces, shifts: planned, employerPlaces: employerPlaces)
    }

    /// Sessions terminées relevées par le GPS à un lieu de taf, sur les derniers jours, dont les heures ont été vues.
    private static func detected(_ context: ModelContext, defaults: UserDefaults, now: Date) -> [WorkSession] {
        let from: Date = now.addingTimeInterval(-TimeInterval(SchedulePlaceReviewRules.reviewDays) * 86400)
        let descriptor: FetchDescriptor<WorkSession> = FetchDescriptor<WorkSession>(
            predicate: #Predicate<WorkSession> { (s: WorkSession) -> Bool in return s.startDate > from })
        let sessions: [WorkSession] = (try? context.fetch(descriptor)) ?? []
        let guessed: Set<String> = Set(PlannedConfirmation(defaults: defaults).guessedIDs)
        let jump: ClockJump? = ClockCheckStore(defaults: defaults).loadAlert()?.jump
        return sessions.filter { (s: WorkSession) -> Bool in
            guard s.source == .gps, s.activity == .work, s.endDate != nil, let place = s.place, isWorkplace(place) else { return false }
            // Fin devinée ou reconstituée, horloge déréglée : ces heures ne prouvent rien.
            if guessed.contains(s.uid.uuidString) || s.note.contains(RecoveryText.noteMarker) { return false }
            if let change = jump { return !ClockChecker.isAffected(sessionStart: s.startDate, sessionEnd: s.endDate, jump: change, now: now) }
            return true
        }
    }

    private static func shifts(at place: Place, _ work: Work) -> [SchedulePlaceShift] {
        return SchedulePlaceReviewRules.shifts(for: place.uid, among: work.shifts, workplaces: work.places, employerPlaces: work.employerPlaces)
    }

    /// Créneaux de taf qui concernent ce lieu, autour de cette date.
    static func shiftIDs(at place: Place, context: ModelContext, now: Date) -> Set<UUID> {
        return Set(shifts(at: place, work(context, now: now)).map { (s: SchedulePlaceShift) -> UUID in return s.id })
    }

    /// Dix minutes dans son magasin un jour sans créneau deviennent des courses. Renvoie les sessions modifiées.
    @discardableResult
    static func sortErrands(context: ModelContext, defaults: UserDefaults, now: Date = Date()) -> [UUID] {
        if !PlannedConfirmation(defaults: defaults).isEnabled { return [] }
        let waiting: [WorkSession] = detected(context, defaults: defaults, now: now).filter { (s: WorkSession) -> Bool in return !s.isConfirmed }
        if waiting.isEmpty { return [] }
        let all: Work = work(context, now: now)
        let shops: Set<String> = Set(defaults.stringArray(forKey: shopsKey) ?? [])
        var changed: [UUID] = []
        for session in waiting {
            guard let place = session.place, let end = session.endDate else { continue }
            let isShop: Bool = place.type == .courses || PlaceKindClassifier.namesShop(place.name) || shops.contains(place.uid.uuidString)
            let planned: [VisitPlannedShift] = shifts(at: place, all).map { (s: SchedulePlaceShift) -> VisitPlannedShift in
                return VisitPlannedShift(start: s.start, end: s.end)
            }
            let visit: VisitContext = VisitContext(placeKey: place.uid.uuidString, placeType: .taf, alsoWorksHere: false,
                                                   start: session.startDate, durationSeconds: end.timeIntervalSince(session.startDate),
                                                   plannedShifts: planned, isShop: isShop)
            let result: ClassificationResult = VisitClassifier.classify(visit, habits: HabitModel(), now: end, calendar: session.calendar)
            if result.activity != .shopping { continue }
            session.activity = .shopping
            session.isConfirmed = true
            changed.append(session.uid)
        }
        if !changed.isEmpty { context.saveOrReport() }
        return changed
    }

    static func rememberShop(_ placeUID: UUID, defaults: UserDefaults) {
        var list: [String] = defaults.stringArray(forKey: shopsKey) ?? []
        if list.contains(placeUID.uuidString) { return }
        list.append(placeUID.uuidString)
        defaults.set(Array(list.suffix(50)), forKey: shopsKey)
    }

    /// Présences d'au moins une heure au taf, une semaine qui a un planning, sans créneau à ce moment-là.
    static func unplanned(context: ModelContext, defaults: UserDefaults, now: Date = Date()) -> [WorkSession] {
        let sessions: [WorkSession] = detected(context, defaults: defaults, now: now)
        if sessions.isEmpty { return [] }
        let all: Work = work(context, now: now)
        return sessions.filter { (s: WorkSession) -> Bool in
            guard let place = s.place, let end = s.endDate else { return false }
            return SchedulePlaceReviewRules.isUnplanned(start: s.startDate, end: end, shifts: shifts(at: place, all), calendar: s.calendar)
        }.sorted { (a: WorkSession, b: WorkSession) -> Bool in return a.startDate > b.startDate }
    }
}
