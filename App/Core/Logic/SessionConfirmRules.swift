import Foundation

/// Deux touchers trop rapprochés : le second viserait un bouton qui vient de changer sous le doigt. Pur.
struct TapGate: Equatable {
    static let delay: TimeInterval = 0.8
    private var last: Date?

    /// Faux si le toucher précédent est trop proche. Un retour en arrière de l'horloge ne bloque rien.
    func isOpen(now: Date) -> Bool {
        guard let previous = last else { return true }
        let gap: TimeInterval = now.timeIntervalSince(previous)
        return gap < 0 || gap >= TapGate.delay
    }

    /// Comme `isOpen`, et ferme la porte derrière un toucher accepté.
    mutating func accepts(now: Date) -> Bool {
        guard isOpen(now: now) else { return false }
        last = now
        return true
    }
}

/// Une session qui attend une réponse, en valeurs simples.
struct PendingSession: Equatable {
    let id: UUID
    let start: Date
    /// nil = arrivée détectée, session encore en cours.
    let end: Date?
    var chosenStart: Date? = nil
    var chosenEnd: Date? = nil
    var unpaid: [BreakInterval] = []
    let calendar: Calendar
}

/// Ce qui est écrit dans une session quand on la confirme.
struct SessionConfirmation: Equatable {
    let id: UUID
    let chosenStart: Date?
    let chosenEnd: Date?
    /// Secondes comptées, 0 pour une session en cours.
    let seconds: Int
}

/// Une façon de tout confirmer d'un coup, avec le total compté.
struct SessionConfirmBatch: Equatable, Identifiable {
    let kind: SessionQuickAnswer.Kind
    let confirmations: [SessionConfirmation]

    var id: String { return kind.rawValue }
    var seconds: Int { return confirmations.reduce(0) { (sum: Int, c: SessionConfirmation) -> Int in sum + c.seconds } }
    /// « Heures pleines, 12 h »
    var title: String {
        let name: String = kind == .fullHours ? "Heures pleines" : "Heures exactes"
        return "\(name), \(Formatting.duration(seconds: seconds))"
    }
}

/// « Je suis juste passé » : la détection a compté une présence qui n'était pas du taf. Pur.
enum PassedByRules {
    /// Au-delà, on ne passe plus : on y était, mais pas pour bosser.
    static let shortVisit: TimeInterval = 3600

    /// Rien pour une session notée à la main ou encore en cours : elle a sa propre suppression.
    static func title(activity: ActivityType, source: SessionSource, start: Date, end: Date?) -> String? {
        guard source == .gps, let end = end else { return nil }
        if end.timeIntervalSince(start) < shortVisit { return "Juste passé" }
        switch activity {
        case .work: return "Pas bossé"
        case .education: return "Pas en cours"
        default: return "Ne pas compter"
        }
    }

    // MARK: Ce que ce « non » apprend

    /// Deux « Juste passé » au même endroit avant d'arrêter de demander.
    static let lessons: Int = 2
    static let margin: TimeInterval = 5 * 60
    static let longestPassage: TimeInterval = 30 * 60
    /// On oublie : un nouveau job au même endroit, une habitude qui change.
    static let memoryDays: Int = 90

    static func detail(seconds: TimeInterval, sessionID: UUID) -> String {
        return "\(max(0, Int(seconds)) / 60) min, retiré par toi (session \(sessionID.uuidString))"
    }

    static func seconds(inDetail detail: String) -> TimeInterval? {
        guard let head = detail.components(separatedBy: " min, retiré").first, head != detail, let minutes = Int(head) else { return nil }
        return TimeInterval(minutes * 60)
    }

    /// Durée sous laquelle une visite hors planning est un simple passage. Nil tant que tu ne l'as pas dit deux fois,
    /// ou si tu as déjà gardé une session aussi courte ici.
    static func passageLimit(passed: [TimeInterval], kept: [TimeInterval]) -> TimeInterval? {
        let short: [TimeInterval] = passed.filter { $0 < shortVisit }
        guard short.count >= lessons, let longest = short.max() else { return nil }
        let limit: TimeInterval = min(longestPassage, longest + margin)
        return kept.contains(where: { $0 <= limit }) ? nil : limit
    }

    /// Dans une carte déjà pleine, le bouton n'apparaît que pour un passage court.
    static func isShort(start: Date, end: Date?) -> Bool {
        guard let end = end else { return false }
        return end.timeIntervalSince(start) < shortVisit
    }
}

/// « Tout confirmer » : les mêmes réponses que session par session. Pur.
enum SessionConfirmRules {
    /// Une heure déjà choisie est gardée. En base exacte, rien n'est figé sauf une heure en doute.
    static func confirmation(for s: PendingSession, kind: SessionQuickAnswer.Kind, base: CalculationBase) -> SessionConfirmation {
        guard let end = s.end else {
            return SessionConfirmation(id: s.id, chosenStart: s.chosenStart, chosenEnd: s.chosenEnd, seconds: 0)
        }
        let kept: SessionConfirmation = make(s, end: end, from: s.chosenStart, to: s.chosenEnd, base: base)
        let isDoubtful: Bool = SessionDurations.hasUnresolvedDoubt(start: s.start, end: end, chosenStart: s.chosenStart,
                                                                   chosenEnd: s.chosenEnd, calendar: s.calendar)
        let hasChoice: Bool = s.chosenStart != nil || s.chosenEnd != nil
        if !isDoubtful && (hasChoice || base == .exact) { return kept }
        let all: [SessionChoice] = SessionChoiceRules.choices(start: s.start, end: end, base: base, unpaid: s.unpaid, calendar: s.calendar)
        guard let answer = (all.first(where: { $0.answer.kind == kind }) ?? all.first)?.answer else { return kept }
        let mixed: SessionConfirmation = make(s, end: end, from: s.chosenStart ?? answer.chosenStart, to: s.chosenEnd ?? answer.chosenEnd, base: base)
        if hasChoice && mixed.seconds > 0 { return mixed }
        return make(s, end: end, from: answer.chosenStart, to: answer.chosenEnd, base: base)
    }

    /// Une seule façon quand les deux comptent pareil, deux sinon : heures pleines puis exactes.
    static func batches(_ sessions: [PendingSession], base: CalculationBase) -> [SessionConfirmBatch] {
        if sessions.isEmpty { return [] }
        let exact: SessionConfirmBatch = SessionConfirmBatch(kind: .exact, confirmations: sessions.map { (s: PendingSession) -> SessionConfirmation in
            confirmation(for: s, kind: .exact, base: base)
        })
        if base == .exact { return [exact] }
        let full: SessionConfirmBatch = SessionConfirmBatch(kind: .fullHours, confirmations: sessions.map { (s: PendingSession) -> SessionConfirmation in
            confirmation(for: s, kind: .fullHours, base: base)
        })
        return full.confirmations.map { $0.seconds } == exact.confirmations.map { $0.seconds } ? [full] : [full, exact]
    }

    private static func make(_ s: PendingSession, end: Date, from: Date?, to: Date?, base: CalculationBase) -> SessionConfirmation {
        let worked = SessionDurations.worked(base: base, start: s.start, end: end, chosenStart: from, chosenEnd: to,
                                             unpaid: s.unpaid, now: end, calendar: s.calendar)
        return SessionConfirmation(id: s.id, chosenStart: from, chosenEnd: to, seconds: worked.seconds)
    }
}
