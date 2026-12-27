import Foundation
import SwiftData

/// Ce que tes « Juste passé » ont appris sur un lieu.
@MainActor
enum PassageMemory {
    /// Durée sous laquelle une visite hors planning n'est ni comptée ni demandée. Nil : rien d'appris.
    static func limit(at placeUID: UUID, context: ModelContext, now: Date) -> TimeInterval? {
        let from: Date = now.addingTimeInterval(-Double(PassedByRules.memoryDays) * 24 * 3600)
        let kind: String = DetectionEventKind.passedBy.rawValue
        let uid: UUID? = placeUID
        let said = FetchDescriptor<DetectionEvent>(predicate: #Predicate<DetectionEvent> { $0.kindRaw == kind && $0.placeUID == uid && $0.date > from })
        let passed: [TimeInterval] = ((try? context.fetch(said)) ?? []).compactMap { PassedByRules.seconds(inDetail: $0.detail) }
        if passed.count < PassedByRules.lessons { return nil }
        let confirmed = FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.isConfirmed && $0.startDate > from })
        // Des sessions illisibles : dans le doute, la question reste.
        guard let sessions = try? context.fetch(confirmed) else { return nil }
        // Des courses au même endroit ne disent rien du taf.
        let kept: [TimeInterval] = sessions.filter { $0.place?.uid == placeUID && ($0.activity == .work || $0.activity == .education) }.compactMap { (s: WorkSession) -> TimeInterval? in
            return s.endDate.map { $0.timeIntervalSince(s.startDate) }
        }
        return PassedByRules.passageLimit(passed: passed, kept: kept)
    }

    /// Sans planning noté, chaque arrivée est hors planning : ça ne dit rien.
    static func hasPlanning(at placeUID: UUID, around date: Date, context: ModelContext) -> Bool {
        let from: Date = date.addingTimeInterval(-14 * 24 * 3600)
        let to: Date = date.addingTimeInterval(14 * 24 * 3600)
        let query = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.start > from && $0.start < to })
        return ((try? context.fetch(query)) ?? []).contains { $0.placeUID == nil || $0.placeUID == placeUID }
    }
}
