import Foundation

/// Relie une arrivée ou un départ détecté au planning (sections 11 et 13). Pur : ne devine jamais une présence.
enum DetectionPlanning {
    /// Une arrivée plus de 90 min avant le créneau n'est pas la sienne.
    static let earlyArrival: TimeInterval = 90 * 60
    /// Écart accepté au début et à la fin pour dire « comme prévu ».
    static let followTolerance: TimeInterval = 15 * 60
    /// Présent pendant le créneau : arrivé un peu avant ou en retard, parti plus tôt ou resté finir. Au-delà, la question est posée.
    static let earlyLimit: TimeInterval = 60 * 60
    static let lateLimit: TimeInterval = 30 * 60
    static let stayLimit: TimeInterval = 90 * 60
    /// Au-delà, une présence dans le même lieu est une nouvelle journée.
    static let stoppedOnSiteMemory: TimeInterval = 12 * 3600

    /// Le créneau de cette arrivée : même activité, même lieu quand il est connu, début le plus proche. Nil si aucun ne convient.
    /// `leaving` : resté sur place pendant la coupure, le créneau va jusqu'au bout de la deuxième partie.
    static func slot(arrival: Date, activity: ActivityType, placeID: UUID?, shifts: [ShiftFact], leaving: Date? = nil) -> ShiftFact? {
        let found: ShiftFact? = ShiftChain.merged(shifts)
            .filter { (s: ShiftFact) -> Bool in
                let samePlace: Bool = s.placeID == nil || placeID == nil || s.placeID == placeID
                return s.activity == activity && samePlace && arrival >= s.start.addingTimeInterval(-earlyArrival) && arrival < s.end
            }
            .min(by: { abs($0.start.timeIntervalSince(arrival)) < abs($1.start.timeIntervalSince(arrival)) })
        guard let slot = found, let date = leaving else { return found }
        return ShiftChain.reached(slot, in: shifts, by: date)
    }

    static func isOnTime(_ date: Date, planned: Date) -> Bool {
        return abs(date.timeIntervalSince(planned)) <= followTolerance
    }

    /// Cette arrivée est celle du créneau.
    static func arrives(_ date: Date, for slot: ShiftFact) -> Bool {
        return date >= slot.start.addingTimeInterval(-earlyLimit) && date <= slot.start.addingTimeInterval(lateLimit)
    }

    /// Tu y étais pendant le créneau : c'est fait, avec les heures vues. Plus rien à demander.
    static func follows(start: Date, end: Date, slot: ShiftFact) -> Bool {
        return arrives(start, for: slot) && end >= slot.end.addingTimeInterval(-lateLimit) && end <= slot.end.addingTimeInterval(stayLimit)
    }

    /// Fin à retenir quand la sortie n'a pas été vue : la fin prévue si elle est passée, sinon l'heure où on t'a vu ailleurs.
    static func missedEnd(start: Date, seenGoneAt: Date, slot: ShiftFact?) -> Date {
        if let planned = slot?.end, planned > start, planned <= seenGoneAt { return planned }
        return max(start, seenGoneAt)
    }

    /// Début à proposer quand on te découvre déjà sur place : celui du créneau en cours. Nil si l'heure vue suffit,
    /// ou si une session a déjà tourné depuis le début du créneau (`lastEnd`).
    static func missedStart(seenAt: Date, slot: ShiftFact?, lastEnd: Date?) -> Date? {
        guard let slot = slot, seenAt < slot.end, seenAt.timeIntervalSince(slot.start) > followTolerance else { return nil }
        if let end = lastEnd, end > slot.start { return nil }
        return slot.start
    }

    /// Sortie courte, puis retour au même endroit : une pause, pas une nouvelle session. Partir à l'heure prévue n'est pas une pause.
    /// `limitMinutes` à 0 : chaque sortie coupe la session.
    static func isBreak(left: Date, back: Date, plannedEnd: Date?, limitMinutes: Int) -> Bool {
        guard back > left, back.timeIntervalSince(left) <= TimeInterval(limitMinutes * 60) else { return false }
        if let end = plannedEnd, left >= end.addingTimeInterval(-followTolerance) { return false }
        return true
    }

    /// Session arrêtée ou supprimée à la main sans avoir quitté le lieu : rouvrir l'app n'en relance pas une.
    /// `lastSession` : dernière session vue ici (sa fin, ou son début si elle n'existe plus). `lastExit` : dernière sortie connue.
    /// `nextShift` : un autre créneau a commencé depuis, on repart.
    static func wasStoppedOnSite(lastSession: Date?, lastExit: Date?, nextShift: Date?, now: Date) -> Bool {
        guard let last = lastSession, now >= last, now.timeIntervalSince(last) < stoppedOnSiteMemory else { return false }
        if let exit = lastExit, exit >= last.addingTimeInterval(-60) { return false }
        if let next = nextShift, next > last, now >= next.addingTimeInterval(-followTolerance) { return false }
        return true
    }

    /// Absence plus courte : le même passage. Sous ce temps, c'est souvent le GPS qui saute alors que tu n'as pas bougé.
    static let newVisitAbsence: TimeInterval = 15 * 60

    /// Vrais passages dans un lieu. Rouvrir l'app sur place note une arrivée de plus : sans absence avant elle, elle ne compte pas.
    /// `entries` : entrées vues par iOS. Une entrée sans sortie connue compte si la dernière présence est assez ancienne.
    static func visits(noted: [Date], entries: [Date], exits: [Date]) -> [Date] {
        let marks: [(date: Date, order: Int)] = (exits.map { ($0, 0) } + entries.map { ($0, 1) } + noted.map { ($0, 2) })
            .sorted { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }
        var kept: [Date] = []
        var awaySince: Date? = nil
        var lastSeen: Date? = nil
        var absence: TimeInterval = 0
        for mark in marks {
            if mark.order == 0 {
                if awaySince == nil { awaySince = mark.date }
                continue
            }
            if let left = awaySince {
                absence = max(absence, mark.date.timeIntervalSince(left))
                awaySince = nil
            } else if mark.order == 1, let seen = lastSeen {
                absence = max(absence, mark.date.timeIntervalSince(seen))
            }
            lastSeen = mark.date
            if mark.order == 2, kept.isEmpty || absence >= newVisitAbsence {
                kept.append(mark.date)
                absence = 0
            }
        }
        return kept
    }

    /// Heure retenue quand la borne est en zone de doute : celle du planning si elle est toute proche, sinon l'heure vue. Nil : rien à choisir.
    static func chosenBound(_ exact: Date, planned: Date, base: CalculationBase, calendar: Calendar) -> Date? {
        if base == .exact || SessionDurations.doubtChoices(for: exact, calendar: calendar) == nil { return nil }
        return isOnTime(exact, planned: planned) ? planned : exact
    }
}

/// Réglage « Sortie courte, puis retour » : au-delà, deux sessions (section 32 : 45 min par défaut).
enum ShortExitSetting {
    static let key: String = "plt.detection.breakMinutes"
    static let defaultMinutes: Int = 45

    static func minutes(_ defaults: UserDefaults = UserDefaults.standard) -> Int {
        return (defaults.object(forKey: key) as? Int) ?? defaultMinutes
    }
}

/// Réglage « Confirmer seul quand ça suit le planning » et mémoire de l'arrivée confirmée sans question.
struct PlannedConfirmation {
    static let enabledKey: String = "plt.detection.confirmsPlanned"
    private static let arrivalKey: String = "plt.detection.confirmedArrival"
    private static let guessedKey: String = "plt.detection.guessed"
    let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults.standard) {
        self.defaults = defaults
    }

    var isEnabled: Bool {
        return (defaults.object(forKey: PlannedConfirmation.enabledKey) as? Bool) ?? true
    }

    /// Sessions dont le début ou la fin est une proposition : jamais confirmées sans réponse.
    var guessedIDs: [String] {
        return defaults.stringArray(forKey: PlannedConfirmation.guessedKey) ?? []
    }

    /// Les 40 dernières suffisent : une vieille question n'est plus posée.
    func addGuess(_ id: UUID) {
        defaults.set(Array((guessedIDs + [id.uuidString]).suffix(40)), forKey: PlannedConfirmation.guessedKey)
    }

    /// Session dont l'arrivée a été confirmée par le planning : si le départ ne suit pas, la question revient.
    var arrivalID: UUID? {
        return defaults.string(forKey: PlannedConfirmation.arrivalKey).flatMap { UUID(uuidString: $0) }
    }

    func setArrival(_ id: UUID?) {
        if let id = id {
            defaults.set(id.uuidString, forKey: PlannedConfirmation.arrivalKey)
        } else {
            defaults.removeObject(forKey: PlannedConfirmation.arrivalKey)
        }
    }
}
