import Foundation

/// Trace locale d'une notification envoyée : sert seulement à proposer de couper un type sans suite.
struct NotificationTrace: Codable, Equatable {
    let id: String
    let type: String
    let date: Date
    var answered: Bool = false
}

/// Règles pures : « ignorée » veut dire ni ouverte ni action dans les 24 h. iOS ne dit pas si elle a été vue.
enum NotificationLearning {
    static let answerDelay: TimeInterval = 24 * 3600
    /// Nombre de rappels de suite sans réaction avant de proposer (spec 123 : « Tu as ignoré 5 rappels »).
    static let ignoredBeforeProposal: Int = 5
    /// Une proposition par type et par mois.
    static let proposalPause: TimeInterval = 30 * 24 * 3600
    static let memory: Int = 200
    /// Types jamais proposés à la coupe (essentiels ou lancés exprès par l'utilisateur).
    static let protectedTypes: Set<String> = ["arrival", "departure", "focus", "vacation_mode"]

    /// Premier type (ordre alphabétique) dont les 5 derniers rappels sont tous restés sans suite.
    static func proposal(traces: [NotificationTrace], muted: Set<String>, lastAnswers: [String: Date], now: Date) -> String? {
        let types: [String] = Set(traces.map { $0.type }).subtracting(muted).subtracting(protectedTypes).sorted()
        for type in types {
            if let last = lastAnswers[type], now.timeIntervalSince(last) < proposalPause { continue }
            let settled: [NotificationTrace] = traces
                .filter { $0.type == type && now.timeIntervalSince($0.date) >= answerDelay }
                .sorted { $0.date < $1.date }
            let recent: ArraySlice<NotificationTrace> = settled.suffix(ignoredBeforeProposal)
            if recent.count == ignoredBeforeProposal && recent.allSatisfy({ !$0.answered }) { return type }
        }
        return nil
    }

    /// Une même notification remplacée ne compte qu'une fois.
    static func recording(_ trace: NotificationTrace, in traces: [NotificationTrace]) -> [NotificationTrace] {
        var next: [NotificationTrace] = traces.filter { !($0.id == trace.id && $0.date == trace.date) }
        next.append(trace)
        return Array(next.suffix(memory))
    }

    /// Marque la dernière notification portant cet identifiant.
    static func answering(_ id: String, in traces: [NotificationTrace]) -> [NotificationTrace] {
        var next: [NotificationTrace] = traces
        if let index = next.lastIndex(where: { $0.id == id }) { next[index].answered = true }
        return next
    }
}

struct NotificationHistoryStore {
    static let tracesKey: String = "plt.notifications.traces"
    static let answersKey: String = "plt.notifications.proposalAnswers"
    let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
    }

    var traces: [NotificationTrace] {
        guard let data = defaults.data(forKey: NotificationHistoryStore.tracesKey) else { return [] }
        return (try? JSONDecoder().decode([NotificationTrace].self, from: data)) ?? []
    }

    private func save(_ traces: [NotificationTrace]) {
        if let data = try? JSONEncoder().encode(traces) { defaults.set(data, forKey: NotificationHistoryStore.tracesKey) }
    }

    func record(id: String, type: String, date: Date) {
        save(NotificationLearning.recording(NotificationTrace(id: id, type: type, date: date), in: traces))
    }

    func markAnswered(id: String) {
        save(NotificationLearning.answering(id, in: traces))
    }

    var lastAnswers: [String: Date] {
        let raw: [String: Double] = (defaults.dictionary(forKey: NotificationHistoryStore.answersKey) as? [String: Double]) ?? [:]
        return raw.mapValues { Date(timeIntervalSince1970: $0) }
    }

    /// L'utilisateur a répondu à la proposition (couper ou garder) : silence d'un mois sur ce type.
    func answerProposal(type: String, now: Date) {
        var raw: [String: Double] = lastAnswers.mapValues { $0.timeIntervalSince1970 }
        raw[type] = now.timeIntervalSince1970
        defaults.set(raw, forKey: NotificationHistoryStore.answersKey)
    }

    func clear() {
        defaults.removeObject(forKey: NotificationHistoryStore.tracesKey)
        defaults.removeObject(forKey: NotificationHistoryStore.answersKey)
    }

    func proposal(now: Date) -> String? {
        let muted: Set<String> = NotificationPreferencesStore(defaults: defaults).load().mutedTypes
        return NotificationLearning.proposal(traces: traces, muted: muted, lastAnswers: lastAnswers, now: now)
    }
}
