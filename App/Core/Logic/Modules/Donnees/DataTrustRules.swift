import Foundation

/// Un événement du journal de détection, en valeurs simples.
struct TrustEvent: Equatable {
    var date: Date
    var kind: DetectionEventKind
    var placeID: UUID?
    /// Session citée par une correction demandée depuis une notification.
    var sessionID: UUID? = nil
    /// Validée par l'app parce que les heures suivaient le planning.
    var isPlanned: Bool = false
}

struct TrustReason: Equatable, Identifiable {
    let text: String
    /// Sessions concernées, pour y aller en un tap.
    var sessionIDs: [UUID] = []
    /// Points perdus, 0 pour une raison positive.
    var isProblem: Bool = true

    var id: String { return text }
}

/// Score de 0 à 100 avec ses raisons. Nil quand il n'y a rien à mesurer.
struct TrustReport: Equatable {
    let score: Int
    let reasons: [TrustReason]

    var level: ReliabilityLevel { return DataTrustRules.level(score) }
}

/// Score de fiabilité (section 127) : il mesure les données, pas le comportement. Barème fixe, écrit dans l'écran.
enum DataTrustRules {
    // Valeur d'une session, sur 100 : choix de l'app, pas une norme.
    static let detectedWaiting: Double = 60
    static let plannedWaiting: Double = 40
    static let doubtPenalty: Double = 30
    static let overlapPenalty: Double = 40
    static let longPenalty: Double = 50
    static let longMinutes: Int = 16 * 60
    static let highFrom: Int = 80
    static let midFrom: Int = 55
    /// Lieux : nombre de sessions regardées, et minimum pour oser un avis.
    static let placeWindow: Int = 10
    static let placeMinimum: Int = 3
    static let placeDays: Int = 90

    static let scale: String = "Une session confirmée, sans heure à choisir, vaut 100. Détectée mais pas confirmée : 60. Issue du planning et pas confirmée : 40. J'enlève 30 s'il reste une heure à choisir, 40 si elle en chevauche une autre, 50 si elle dépasse 16 h. Un créneau de taf prévu sans aucune heure vaut 0. Chaque session pèse selon sa durée."

    static func level(_ score: Int) -> ReliabilityLevel {
        if score >= highFrom { return .high }
        if score >= midFrom { return .mid }
        return .low
    }

    static func isDoubtful(_ s: SessionFact, base: CalculationBase, calendar: Calendar) -> Bool {
        if base == .exact { return false }
        return SessionDurations.hasUnresolvedDoubt(start: s.start, end: s.end, chosenStart: s.chosenStart,
                                                   chosenEnd: s.chosenEnd, calendar: calendar)
    }

    /// Fiabilité d'une session seule. Nil si elle tourne encore.
    static func session(_ s: SessionFact, others: [SessionFact], base: CalculationBase, now: Date, calendar: Calendar) -> TrustReport? {
        guard let end = s.end else { return nil }
        var points: Double = 100
        var reasons: [TrustReason] = []
        if !s.isConfirmed {
            points = s.source == .planning ? plannedWaiting : detectedWaiting
            reasons.append(TrustReason(text: s.source == .planning ? "Issue du planning, pas confirmée" : "Pas encore confirmée", sessionIDs: [s.id]))
        }
        if isDoubtful(s, base: base, calendar: calendar) {
            points -= doubtPenalty
            reasons.append(TrustReason(text: "Une heure à choisir", sessionIDs: [s.id]))
        }
        let clash: Bool = others.contains(where: { $0.id != s.id && $0.start < end && ($0.end ?? now) > s.start })
        if clash {
            points -= overlapPenalty
            reasons.append(TrustReason(text: "Chevauche une autre session", sessionIDs: [s.id]))
        }
        if s.exactMinutes(now: now) > longMinutes {
            points -= longPenalty
            reasons.append(TrustReason(text: "Dure plus de 16 h", sessionIDs: [s.id]))
        }
        return TrustReport(score: Int(max(0, points).rounded()), reasons: reasons)
    }

    /// Fiabilité d'une période : moyenne des sessions terminées et des créneaux de taf passés sans heures, pesée par la durée.
    static func period(_ interval: DateInterval, facts: AppFacts, now: Date, calendar: Calendar) -> TrustReport? {
        let done: [SessionFact] = facts.sessions.filter { $0.end != nil && $0.start >= interval.start && $0.start < interval.end }
        var weight: Double = 0
        var total: Double = 0
        var waiting: [UUID] = []
        var doubtful: [UUID] = []
        var clashing: [UUID] = []
        var long: [UUID] = []
        for s in done {
            let near: [SessionFact] = facts.sessions.filter { $0.start < (s.end ?? now) && ($0.end ?? now) > s.start }
            guard let report = session(s, others: near, base: facts.base, now: now, calendar: calendar) else { continue }
            let w: Double = Double(max(1, s.exactMinutes(now: now)))
            weight += w
            total += w * Double(report.score)
            if !s.isConfirmed { waiting.append(s.id) }
            if isDoubtful(s, base: facts.base, calendar: calendar) { doubtful.append(s.id) }
            if near.count > 1 { clashing.append(s.id) }
            if s.exactMinutes(now: now) > longMinutes { long.append(s.id) }
        }
        let missing: [ShiftFact] = facts.shifts(in: interval, activity: .work).filter { (shift: ShiftFact) -> Bool in
            return shift.end <= now && shift.start >= interval.start
                && !facts.sessions.contains(where: { $0.start < shift.end && ($0.end ?? now) > shift.start })
                && !facts.leaves.contains(where: { isLeave($0, covering: shift.start, calendar: calendar) })
        }
        for shift in missing { weight += Double(max(1, shift.minutes)) }
        if weight == 0 { return nil }

        var reasons: [TrustReason] = []
        if !waiting.isEmpty { reasons.append(TrustReason(text: DonneesText.plural(waiting.count, "session à confirmer", "sessions à confirmer"), sessionIDs: waiting)) }
        if !doubtful.isEmpty { reasons.append(TrustReason(text: DonneesText.plural(doubtful.count, "session avec une heure à choisir", "sessions avec une heure à choisir"), sessionIDs: doubtful)) }
        if !clashing.isEmpty { reasons.append(TrustReason(text: DonneesText.plural(clashing.count, "session qui se chevauche", "sessions qui se chevauchent"), sessionIDs: clashing)) }
        if !long.isEmpty { reasons.append(TrustReason(text: DonneesText.plural(long.count, "session de plus de 16 h", "sessions de plus de 16 h"), sessionIDs: long)) }
        if !missing.isEmpty { reasons.append(TrustReason(text: DonneesText.plural(missing.count, "créneau de taf prévu sans heures", "créneaux de taf prévus sans heures"))) }
        return TrustReport(score: Int((total / weight).rounded()), reasons: reasons)
    }

    private static func isLeave(_ leave: LeaveFact, covering date: Date, calendar: Calendar) -> Bool {
        let day: Date = calendar.startOfDay(for: date)
        return calendar.startOfDay(for: leave.startDay) <= day && calendar.startOfDay(for: leave.endDay) >= day
    }

    /// Fiabilité de la DÉTECTION à un lieu : ses dernières sessions terminées (90 jours), depuis la première détectée. Nil avec moins de 3 sessions.
    /// Avant elle, rien n'était à détecter : des heures ajoutées après coup ne disent rien du lieu.
    /// Détectée et confirmée 100, détectée en attente 60, saisie à la main 40 (je l'ai ratée, ou tu as préféré l'écrire) ;
    /// moins 40 si tu as demandé une correction, moins 10 au total s'il y a eu plus d'entrées refusées que d'arrivées confirmées.
    static func place(_ placeID: UUID, sessions: [SessionFact], events: [TrustEvent], now: Date) -> TrustReport? {
        let since: Date = now.addingTimeInterval(-Double(placeDays) * 86_400)
        let mine: [SessionFact] = sessions.filter { $0.placeID == placeID && $0.end != nil && $0.start >= since && $0.start <= now }
        guard let first = mine.filter({ $0.source == .gps }).map({ $0.start }).min() else { return nil }
        let here: [SessionFact] = mine
            .filter { $0.start >= first }
            .sorted { $0.start > $1.start }
        let recent: [SessionFact] = Array(here.prefix(placeWindow))
        if recent.count < placeMinimum { return nil }
        let corrected: Set<UUID> = Set(events.filter { $0.kind == .userCorrected }.compactMap { $0.sessionID })
        let manual: Int = recent.filter { $0.source != .gps }.count
        let waiting: [UUID] = recent.filter { $0.source == .gps && !$0.isConfirmed }.map { $0.id }
        let fixed: [UUID] = recent.filter { corrected.contains($0.id) }.map { $0.id }
        var total: Double = 0
        for s in recent {
            var points: Double = s.source != .gps ? 40 : (s.isConfirmed ? 100 : 60)
            if corrected.contains(s.id) { points -= 40 }
            total += max(0, points)
        }
        let placeEvents: [TrustEvent] = events.filter { $0.placeID == placeID && $0.date >= since }
        let refused: Int = placeEvents.filter { $0.kind == .entryRejected }.count
        let arrived: Int = placeEvents.filter { $0.kind == .arrivalConfirmed }.count
        let shaky: Bool = refused > arrived
        let score: Int = max(0, Int((total / Double(recent.count)).rounded()) - (shaky ? 10 : 0))

        var reasons: [TrustReason] = []
        let good: Int = recent.filter { $0.source == .gps && $0.isConfirmed && !corrected.contains($0.id) }.count
        if good > 0 { reasons.append(TrustReason(text: "\(good) sur \(recent.count) détectées et confirmées sans correction", isProblem: false)) }
        if manual > 0 { reasons.append(TrustReason(text: "\(manual) sur \(recent.count) saisies à la main ou issues du planning")) }
        if !waiting.isEmpty { reasons.append(TrustReason(text: "\(waiting.count) en attente de confirmation", sessionIDs: waiting)) }
        if !fixed.isEmpty { reasons.append(TrustReason(text: "\(fixed.count) à corriger d'après toi", sessionIDs: fixed)) }
        if shaky { reasons.append(TrustReason(text: "Plus d'entrées refusées que d'arrivées confirmées")) }
        return TrustReport(score: score, reasons: reasons)
    }

    static let plannedDetail: String = "Comme prévu au planning"

    /// Le même détail, sans l'identifiant que personne ne lit.
    static func readable(_ detail: String) -> String {
        guard sessionID(inDetail: detail) != nil, let cut = detail.range(of: " (session ") else { return detail }
        return String(detail[..<cut.lowerBound])
    }

    /// Identifiant de session cité dans le détail d'un événement (« (session UUID) »).
    static func sessionID(inDetail detail: String) -> UUID? {
        let found: [[String]] = DonneesText.matches("[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}", in: detail)
        return found.first.flatMap { UUID(uuidString: $0[0]) }
    }
}

/// Phase de rodage (section 139) : 14 jours ou 10 confirmations, prolongée si beaucoup de corrections.
struct BreakInState: Equatable {
    let confirmed: Int
    let target: Int
    let corrected: Int
    /// « Juste passé » : dire non est aussi une réponse.
    var passed: Int = 0
    let isFinished: Bool
    /// Sessions détectées à confirmer, les plus récentes, 3 au plus.
    let questions: [UUID]
    let hasDetections: Bool

    /// Validées, retirées : tout ce qui est réglé.
    var checked: Int { return confirmed + passed }
    var fraction: Double { return min(1, Double(checked) / Double(max(1, target))) }
}

enum BreakInRules {
    static let baseTarget: Int = 10
    static let days: Int = 14
    static let maxQuestions: Int = 3

    enum Origin: Equatable {
        case you, planning

        var text: String { return self == .you ? "Validée par toi" : "Validée par ton planning" }
    }

    /// Qui a validé cette session. Nil quand le journal ne le dit pas : rien n'est deviné.
    static func origin(of session: SessionFact, events: [TrustEvent]) -> Origin? {
        guard session.isConfirmed else { return nil }
        if events.contains(where: { $0.kind == .arrivalConfirmed && !$0.isPlanned && $0.sessionID == session.id }) { return .you }
        let isPlanned: Bool = events.contains { (e: TrustEvent) -> Bool in
            guard e.isPlanned, e.kind == .departureConfirmed else { return false }
            if let id = e.sessionID { return id == session.id }
            return e.placeID == session.placeID && session.end.map { abs($0.timeIntervalSince(e.date)) < 1 } ?? false
        }
        return isPlanned ? .planning : nil
    }

    /// Corrections au-delà d'une sur cinq : 5 confirmations de plus, et la limite de 14 jours ne s'applique plus.
    static func state(sessions: [SessionFact], events: [TrustEvent], now: Date, calendar: Calendar) -> BreakInState {
        let detected: [SessionFact] = sessions.filter { $0.source == .gps && $0.end != nil }
        let confirmed: Int = detected.filter { $0.isConfirmed }.count
        let ids: Set<UUID> = Set(detected.map { $0.id })
        let corrected: Int = Set(events.filter { $0.kind == .userCorrected }.compactMap { $0.sessionID }).intersection(ids).count
        // Une session remise par « Annuler » n'est plus un « non ».
        let passed: Int = Set(events.filter { $0.kind == .passedBy }.compactMap { $0.sessionID }).subtracting(sessions.map { $0.id }).count
        let struggling: Bool = corrected * 5 > detected.count + passed
        let target: Int = struggling ? baseTarget + 5 : baseTarget
        var old: Bool = false
        if let first = detected.map({ $0.start }).min(), let limit = calendar.date(byAdding: .day, value: days, to: first) {
            old = now >= limit
        }
        let finished: Bool = confirmed + passed >= target || (old && !struggling)
        let waiting: [UUID] = detected.filter { !$0.isConfirmed }.sorted { $0.start > $1.start }.prefix(maxQuestions).map { $0.id }
        return BreakInState(confirmed: confirmed, target: target, corrected: corrected, passed: passed, isFinished: finished,
                            questions: waiting, hasDetections: !detected.isEmpty || passed > 0)
    }
}
