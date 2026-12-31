import Foundation
import SwiftData

/// Note tout seul les créneaux où la position t'a vu au taf. Même réglage que « Confirmer seul quand ça suit le planning ».
@MainActor
enum SeenShifts {
    static let handledKey: String = "plt.planning.seenHandled"

    private struct SettleKey: Equatable {
        let facts: AppFacts
        let container: ObjectIdentifier
        let revision: Int
        let minute: Int
    }

    private static var settled: SettleKey? = nil

    /// Tout ce qui se règle sans toi, dans l'ordre : les heures vues d'abord, celles du planning seulement à défaut.
    static func settle(facts: AppFacts, in context: ModelContext) {
        if DemoMode.shared.isOn { return }
        // Rien n'a bougé depuis la dernière fois dans cette minute : passer d'un onglet à l'autre ne relit pas deux ans d'heures.
        let key: SettleKey = SettleKey(facts: facts, container: ObjectIdentifier(context.container), revision: DataRevision.shared.current,
                                       minute: Int(Date().timeIntervalSinceReferenceDate / 60))
        if key == settled { return }
        settled = key
        _ = PlannedConfirmation().confirmPast(in: context, base: AppSettings().calculationBase)
        sync(facts: facts, in: context)
        PastPlanning.sync(in: context)
    }

    /// Ces créneaux ont eu leur session : si tu la supprimes, elle ne revient pas toute seule.
    static func markHandled(_ ids: [UUID], defaults: UserDefaults = UserDefaults.standard) {
        if ids.isEmpty { return }
        let known: [String] = defaults.stringArray(forKey: handledKey) ?? []
        let new: [String] = ids.map { $0.uuidString }.filter { !known.contains($0) }
        if !new.isEmpty { defaults.set(known + new, forKey: handledKey) }
    }

    /// Même chose sur la base telle qu'elle est, juste après un ajout.
    static func sync(in context: ModelContext) -> [UUID] {
        guard let facts = try? FactsBuilder.load(context: context, base: .exact) else { return [] }
        return sync(facts: facts, in: context)
    }

    /// Renvoie les sessions ajoutées.
    @discardableResult
    static func sync(facts: AppFacts, in context: ModelContext, now: Date = Date(), calendar: Calendar = Calendar.current,
                     defaults: UserDefaults = UserDefaults.standard, visits: ((UUID) -> [PlaceVisitObservation])? = nil) -> [UUID] {
        if DemoMode.shared.isOn || !PlannedConfirmation(defaults: defaults).isEnabled { return [] }
        let stored: [String] = defaults.stringArray(forKey: handledKey) ?? []
        var handled: Set<UUID> = Set(stored.compactMap { UUID(uuidString: $0) })
        let known: Set<UUID> = handled
        handled.formUnion(SeenShiftRules.covered(facts: facts, now: now))
        let refused: Set<String> = Set(PlannedWorkDismissals.decode(defaults.data(forKey: PlannedWorkDismissals.key) ?? Data()).keys)
        let log: PlaceVisitLog = PlaceVisitLog(defaults: defaults)
        let found: [SeenShiftRules.Found] = SeenShiftRules.found(facts: facts, visits: visits ?? { log.visits($0) }, handled: handled, refused: refused,
                                                                now: now, calendar: calendar)
        var added: [UUID] = []
        for item in found {
            let end: Date = item.hours.end
            let start: Date = item.hours.start
            let near: [WorkSession] = (try? context.fetch(FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate < end }))) ?? []
            if near.contains(where: { ($0.endDate ?? now) > start }) { continue }
            let session: WorkSession = PastPlanning.make(activity: .work, start: start, end: end, placeUID: item.shift.placeID, context: context)
            session.source = .gps
            context.insert(session)
            handled.insert(item.shift.id)
            added.append(session.uid)
        }
        if !added.isEmpty && !context.saveOrReport() { return [] }
        // Les créneaux effacés ou trop vieux sortent de la mémoire.
        let oldest: Date = now.addingTimeInterval(-Double(SeenShiftRules.memoryDays + 1) * 86_400)
        let alive: Set<UUID> = Set(facts.shifts.filter { $0.start >= oldest }.map { $0.id })
        let kept: Set<UUID> = handled.intersection(alive)
        if kept != known { defaults.set(kept.map { $0.uuidString }.sorted(), forKey: handledKey) }
        return added
    }
}
