import Foundation
import SwiftData

/// Note tout seul les créneaux où la position t'a vu au taf. Même réglage que « Confirmer seul quand ça suit le planning ».
@MainActor
enum SeenShifts {
    static let handledKey: String = "plt.planning.seenHandled"

    /// Renvoie le nombre de sessions ajoutées.
    @discardableResult
    static func sync(facts: AppFacts, in context: ModelContext, now: Date = Date(), calendar: Calendar = Calendar.current,
                     defaults: UserDefaults = UserDefaults.standard, visits: ((UUID) -> [PlaceVisitObservation])? = nil) -> Int {
        if DemoMode.shared.isOn || !PlannedConfirmation(defaults: defaults).isEnabled { return 0 }
        let stored: [String] = defaults.stringArray(forKey: handledKey) ?? []
        var handled: Set<UUID> = Set(stored.compactMap { UUID(uuidString: $0) })
        let known: Set<UUID> = handled
        handled.formUnion(SeenShiftRules.covered(facts: facts, now: now))
        let refused: Set<String> = Set(PlannedWorkDismissals.decode(defaults.data(forKey: PlannedWorkDismissals.key) ?? Data()).keys)
        let log: PlaceVisitLog = PlaceVisitLog(defaults: defaults)
        let found: [SeenShiftRules.Found] = SeenShiftRules.found(facts: facts, visits: visits ?? { log.visits($0) }, handled: handled, refused: refused,
                                                                now: now, calendar: calendar)
        var count: Int = 0
        for item in found {
            let end: Date = item.hours.end
            let start: Date = item.hours.start
            let near: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate < end }))) ?? []
            if near.contains(where: { ($0.endDate ?? now) > start }) { continue }
            let session: WorkSession = PastPlanning.make(activity: .work, start: start, end: end, placeUID: item.shift.placeID, context: context)
            session.source = .gps
            context.insert(session)
            handled.insert(item.shift.id)
            count += 1
        }
        if count > 0 && !context.saveOrReport() { return 0 }
        // Les créneaux effacés ou trop vieux sortent de la mémoire.
        let oldest: Date = now.addingTimeInterval(-Double(SeenShiftRules.memoryDays + 1) * 86_400)
        let alive: Set<UUID> = Set(facts.shifts.filter { $0.start >= oldest }.map { $0.id })
        let kept: Set<UUID> = handled.intersection(alive)
        if kept != known { defaults.set(kept.map { $0.uuidString }.sorted(), forKey: handledKey) }
        return count
    }
}
