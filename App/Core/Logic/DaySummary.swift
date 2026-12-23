import Foundation

/// Une session vue par l'accueil : uniquement des valeurs simples, sans SwiftData.
struct DaySessionInput: Equatable {
    let id: UUID
    let start: Date
    /// nil = session en cours.
    let end: Date?
    let activity: ActivityType
    let chosenStart: Date?
    let chosenEnd: Date?
    /// Pauses non payées, retirées des totaux.
    let unpaid: [BreakInterval]

    init(id: UUID = UUID(), start: Date, end: Date?, activity: ActivityType, chosenStart: Date? = nil, chosenEnd: Date? = nil,
         unpaid: [BreakInterval] = []) {
        self.id = id
        self.start = start
        self.end = end
        self.activity = activity
        self.chosenStart = chosenStart
        self.chosenEnd = chosenEnd
        self.unpaid = unpaid
    }
}

/// Total d'une activité sur une journée.
struct ActivityDayTotal: Equatable {
    /// Secondes retenues selon la base de calcul (exact si une borne est en doute sans choix, ou si une session tourne).
    let seconds: Int
    /// Secondes exactes de la journée pour cette activité.
    let exactSeconds: Int
    /// Nombre de sessions qui touchent la journée.
    let sessionCount: Int
    /// Vrai si une borne est en zone de doute sans choix : la valeur affichée est l'exacte, "à confirmer".
    let isProvisional: Bool
    /// Vrai si une session de cette activité est en cours.
    let hasLive: Bool
}

/// Ce que la carte "Maintenant" doit montrer.
enum NowDecision: Equatable {
    /// Une session détectée (en cours ou finie) attend un « oui, c'est bon ».
    case confirmDetected(UUID)
    /// Une session tourne et n'attend rien : la montrer, et proposer l'arrêt quand elle devrait être finie.
    case confirmRunning(UUID)
    /// Une session finie a une borne en zone de doute sans choix.
    case chooseDoubt(UUID)
    /// Aucune session du tout : premier jour.
    case firstDay
    /// Rien à faire.
    case calm
}

/// Candidat pour la carte "Maintenant".
struct NowCandidate: Equatable {
    let id: UUID
    let start: Date
    let end: Date?
    let hasUnresolvedDoubt: Bool
    /// Session détectée que l'utilisateur n'a pas encore confirmée.
    var needsConfirmation: Bool = false
    /// Taf et cours d'abord : une session qui ne compte dans aucun total peut attendre.
    var isCounted: Bool = true
}

/// « Pas maintenant » : la même question revient plus tard, de moins en moins souvent.
struct NowPostpone: Codable, Equatable {
    var until: Date
    var count: Int

    /// 1 h, puis 4 h, puis 24 h (choix de l'app, la spec 122 demande seulement que la priorité baisse).
    static func next(after previous: NowPostpone?, now: Date) -> NowPostpone {
        let count: Int = (previous?.count ?? 0) + 1
        let hours: Double = count == 1 ? 1 : (count == 2 ? 4 : 24)
        return NowPostpone(until: now.addingTimeInterval(hours * 3600), count: count)
    }
}

/// Mémoire des « Pas maintenant », par session.
struct NowPostponeStore {
    static let key: String = "plt.now_card.postponed"
    let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
    }

    func load() -> [UUID: NowPostpone] {
        guard let data = defaults.data(forKey: NowPostponeStore.key) else { return [:] }
        return (try? JSONDecoder().decode([UUID: NowPostpone].self, from: data)) ?? [:]
    }

    func active(now: Date) -> Set<UUID> {
        return Set(load().filter { $0.value.until > now }.keys)
    }

    func postpone(_ id: UUID, now: Date) {
        // Oublie les reports de plus d'un mois.
        var all: [UUID: NowPostpone] = load().filter { now.timeIntervalSince($0.value.until) < 30 * 86_400 }
        all[id] = NowPostpone.next(after: all[id], now: now)
        save(all)
    }

    func clear(_ id: UUID) {
        var all: [UUID: NowPostpone] = load()
        all[id] = nil
        save(all)
    }

    private func save(_ all: [UUID: NowPostpone]) {
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: NowPostponeStore.key) }
    }
}

/// Totaux de la journée et décision de la carte "Maintenant". Logique pure.
enum DaySummary {

    private static func dayBounds(day: Date, calendar: Calendar) -> (start: Date, end: Date) {
        let s = calendar.startOfDay(for: day)
        let e = calendar.date(byAdding: .day, value: 1, to: s) ?? s.addingTimeInterval(86400)
        return (s, e)
    }

    private static func seconds(from a: Date, to b: Date) -> Int {
        return max(0, Int(b.timeIntervalSince(a).rounded()))
    }

    /// Vrai si la session recouvre la journée (la fin vaut `now` si elle tourne).
    static func overlapsDay(start: Date, end: Date?, day: Date, now: Date, calendar: Calendar) -> Bool {
        let b = dayBounds(day: day, calendar: calendar)
        let rawEnd: Date = end ?? now
        let s: Date = max(start, b.start)
        let e: Date = min(rawEnd, b.end)
        return e > s
    }

    /// Total d'une activité pour la journée `day`. Une session à cheval sur minuit ne compte que sa part du jour.
    /// Base heures pleines : bornes arrondies ou choisies, tronquées à la journée. Si une borne est en doute sans choix,
    /// la session compte sa valeur exacte et le total est provisoire. Une session en cours compte toujours son exact.
    static func total(activity: ActivityType,
                      day: Date,
                      inputs: [DaySessionInput],
                      base: CalculationBase,
                      now: Date,
                      calendar: Calendar) -> ActivityDayTotal {
        let b = dayBounds(day: day, calendar: calendar)
        var retained = 0
        var exact = 0
        var count = 0
        var provisional = false
        var live = false

        for input in inputs {
            if input.activity != activity { continue }
            let rawEnd: Date = input.end ?? now
            let exactStart: Date = max(input.start, b.start)
            let exactEnd: Date = min(rawEnd, b.end)
            if exactEnd <= exactStart { continue }

            count += 1
            let exactPart = seconds(from: exactStart, to: exactEnd)
                - BreaksRules.unpaidSeconds(input.unpaid, from: exactStart, to: exactEnd, now: now)
            exact += exactPart

            if input.end == nil {
                live = true
                retained += exactPart
                continue
            }
            switch base {
            case .exact:
                retained += exactPart
            case .fullHours:
                let rs: Date? = SessionDurations.resolvedBound(exact: input.start, chosen: input.chosenStart, calendar: calendar)
                let re: Date? = SessionDurations.resolvedBound(exact: rawEnd, chosen: input.chosenEnd, calendar: calendar)
                if let rs = rs, let re = re {
                    let s: Date = max(rs, b.start)
                    let e: Date = min(re, b.end)
                    retained += seconds(from: s, to: e) - BreaksRules.unpaidSeconds(input.unpaid, from: s, to: e, now: now)
                } else {
                    provisional = true
                    retained += exactPart
                }
            }
        }
        return ActivityDayTotal(seconds: retained, exactSeconds: exact, sessionCount: count, isProvisional: provisional, hasLive: live)
    }

    /// Valeur de la tuile : "3 h 00", "0 h" quand il n'y a rien.
    static func tileValue(_ total: ActivityDayTotal) -> String {
        if total.seconds == 0 { return "0 h" }
        return Formatting.duration(seconds: total.seconds)
    }

    /// Note de la tuile.
    static func tileNote(_ total: ActivityDayTotal, base: CalculationBase) -> String {
        if total.sessionCount == 0 { return "Rien pour l'instant" }
        if total.isProvisional { return "À confirmer, exact \(Formatting.duration(seconds: total.exactSeconds))" }
        if total.hasLive { return "En cours" }
        if base == .fullHours && total.exactSeconds / 60 != total.seconds / 60 {
            return "Heures pleines, exact \(Formatting.duration(seconds: total.exactSeconds))"
        }
        if total.sessionCount == 1 { return "1 session" }
        return "\(total.sessionCount) sessions"
    }

    /// Au-delà, une session non confirmée relève de la revue de la semaine, pas de l'Accueil (choix de l'app).
    static let confirmationWindow: TimeInterval = 14 * 86_400

    static func asksConfirmation(isConfirmed: Bool, start: Date, now: Date) -> Bool {
        return !isConfirmed && now.timeIntervalSince(start) < confirmationWindow
    }

    /// Tout ce qui attend une réponse, le plus récent d'abord : confirmations et zones de doute.
    static func waiting(candidates: [NowCandidate]) -> [NowCandidate] {
        return candidates
            .filter { $0.needsConfirmation || ($0.end != nil && $0.hasUnresolvedDoubt) }
            .sorted { (a: NowCandidate, b: NowCandidate) -> Bool in
                if a.isCounted != b.isCounted { return a.isCounted }
                return a.start > b.start
            }
    }

    /// Vrai si une session en cours devrait être finie : fin prévue dépassée, ou plus de 10 h sans fin prévue (choix de l'app).
    static func looksFinished(start: Date, plannedEnd: Date?, now: Date) -> Bool {
        if let end = plannedEnd { return now >= end }
        return now.timeIntervalSince(start) >= 10 * 3600
    }

    /// Fin prévue du créneau de même activité qui recouvre le début de la session (ou commence dans les 2 h).
    static func plannedEnd(sessionStart: Date, activity: ActivityType, shifts: [ShiftFact]) -> Date? {
        return shifts
            .filter { $0.activity == activity && $0.end > sessionStart && $0.start <= sessionStart.addingTimeInterval(2 * 3600) }
            .min(by: { $0.start < $1.start })?.end
    }

    /// Fin prévue déjà passée d'une session en cours, à proposer comme heure d'arrêt. nil si elle n'est pas passée ou inconnue.
    static func overdueEnd(start: Date, activity: ActivityType, shifts: [ShiftFact], now: Date) -> Date? {
        guard let end = plannedEnd(sessionStart: start, activity: activity, shifts: shifts), now >= end else { return nil }
        return end
    }

    /// "Bien joué, 3 h 00 de taf aujourd'hui. Demain : cours à 08:00."
    static func calmMessage(workSeconds: Int, nextShift: ShiftFact?, now: Date, calendar: Calendar) -> String {
        var parts: [String] = []
        if workSeconds >= 60 {
            parts.append("Bien joué, \(Formatting.duration(seconds: workSeconds)) de taf aujourd'hui.")
        }
        if let shift = nextShift {
            let today: Date = calendar.startOfDay(for: now)
            let gap: Int = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: shift.start)).day ?? 0
            let what: String = "\(shift.activity.title.lowercased()) à \(Formatting.clock(shift.start, calendar: calendar))"
            if gap == 0 {
                parts.append("Plus tard aujourd'hui : \(what).")
            } else if gap == 1 {
                parts.append("Demain : \(what).")
            }
        }
        if parts.isEmpty { return "Je te préviens s'il y a un truc à confirmer." }
        return parts.joined(separator: " ")
    }

    /// Décision de la carte "Maintenant". Priorité : arrivée détectée à confirmer, session en cours (la plus récente),
    /// puis doute à lever ou confirmation sur une session finie (la plus récente), puis premier jour si aucune session
    /// n'existe, sinon calme. `postponed` : questions repoussées par « Pas maintenant ».
    static func decideNow(candidates: [NowCandidate], postponed: Set<UUID> = []) -> NowDecision {
        var running: NowCandidate?
        for c in candidates where c.end == nil {
            if let r = running {
                if c.start > r.start { running = c }
            } else {
                running = c
            }
        }
        if let r = running {
            let asks: Bool = r.needsConfirmation && !postponed.contains(r.id)
            return asks ? .confirmDetected(r.id) : .confirmRunning(r.id)
        }

        if let first = waiting(candidates: candidates).first(where: { !postponed.contains($0.id) }) {
            return first.hasUnresolvedDoubt ? .chooseDoubt(first.id) : .confirmDetected(first.id)
        }

        if candidates.isEmpty { return .firstDay }
        return .calm
    }
}
