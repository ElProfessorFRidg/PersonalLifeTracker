import Foundation

/// Un lieu vu par le moteur : aucune dépendance à CoreLocation ni à SwiftData.
struct DetectionPlace: Equatable {
    let uid: UUID
    let name: String
    let type: PlaceType
    let alsoWorksHere: Bool

    init(uid: UUID, name: String, type: PlaceType, alsoWorksHere: Bool = false) {
        self.uid = uid
        self.name = name
        self.type = type
        self.alsoWorksHere = alsoWorksHere
    }

    /// Les lieux à double usage sont classés après le départ, quand la durée est connue.
    var createsSessions: Bool {
        return type == .taf || type == .cours
    }

    var isMixedUse: Bool { type == .courses && alsoWorksHere }
}

/// Ce que le moteur reçoit.
enum DetectionInput: Equatable {
    /// Entrée dans la zone d'un lieu. `accuracy` en mètres, nil si inconnue.
    case entered(place: DetectionPlace, date: Date, accuracy: Double?)
    case exited(place: DetectionPlace, date: Date)
    case presenceVerified(place: DetectionPlace, date: Date)
    /// iOS dit qu'on est hors de la zone, sans avoir vu l'heure de sortie : oublie une arrivée restaurée sans preuve de présence.
    case absenceVerified(place: DetectionPlace, date: Date)
    /// Une position précise te montre loin du lieu de la session en cours : la sortie n'a jamais été vue.
    case seenAway(place: DetectionPlace, date: Date)
    /// Le temps passe : les délais (présence minimale, délai de grâce) sont évalués.
    case tick(date: Date)
}

enum DetectionBound: Equatable {
    case arrival
    case departure
}

struct OpenMixedVisit: Codable, Equatable {
    let entered: Date
    let dwellConfirmed: Bool
    var exited: Date? = nil
}

/// Délais en cours des lieux ordinaires (présence minimale, délai de grâce), gardés sur disque pour survivre à la mort de l'app.
/// Les lieux à double usage ont leur propre sauvegarde (`OpenMixedVisit`).
struct OpenDetectionDelays: Codable, Equatable {
    struct Arrival: Codable, Equatable {
        let entered: Date
        let accuracy: Double?
        /// Vrai si l'arrivée attend une preuve de présence (l'app était morte à la fin du délai).
        var needsPresence: Bool = false
    }

    var arrivals: [UUID: Arrival] = [:]
    var departures: [UUID: Date] = [:]

    var isEmpty: Bool { return arrivals.isEmpty && departures.isEmpty }
}

/// Ce que le moteur demande à l'extérieur de faire. Les dates sont exactes, jamais arrondies.
enum DetectionDecision: Equatable {
    /// Démarrer une session à `date` (l'heure de l'entrée, pas celle du calcul).
    case startSession(place: DetectionPlace, date: Date, isUncertain: Bool)
    /// Arrêter la session en cours à `date` (l'heure de la sortie, pas celle de la fin du délai de grâce).
    case stopSession(place: DetectionPlace, date: Date)
    /// La sortie de ce lieu n'a pas été vue, mais tu es ailleurs à `seenAt` : la session s'arrête, l'heure reste à confirmer.
    case missedDeparture(place: DetectionPlace, elsewhere: DetectionPlace?, seenAt: Date)
    /// Passage trop court : aucune session.
    case ignoreShortVisit(place: DetectionPlace, entered: Date, exited: Date)
    /// Demander à l'utilisateur de confirmer l'arrivée ou le départ à `date`.
    case askConfirmation(place: DetectionPlace, bound: DetectionBound, date: Date)
    /// Lieu de courses : visite notée, pas de session comptée.
    case noteVisit(place: DetectionPlace, entered: Date)
    /// Une session tourne déjà : l'entrée dans ce lieu ne démarre rien.
    case skipBecauseSessionRunning(place: DetectionPlace, date: Date)
    /// Retour dans la zone pendant le délai de grâce : la session continue.
    case departureCancelled(place: DetectionPlace, date: Date)
    /// Sortie d'un lieu dont on n'avait pas vu l'entrée et sans session en cours : rien à faire.
    case ignoreExitWithoutEntry(place: DetectionPlace, date: Date)
    /// Fin d'une visite notée dans un lieu de courses où l'on travaille aussi (section 11) : la durée est connue,
    /// l'appelant peut la classer (travail ou courses). Jamais émis pour un lieu de courses ordinaire.
    case visitEnded(place: DetectionPlace, entered: Date, exited: Date)
}

/// Machine à états de la détection (sections 8, 13 et 14). Foundation seulement.
/// Le moteur ne lit jamais l'horloge : toutes les dates viennent des événements.
struct DetectionEngine {

    // MARK: Seuils (choix de l'app : la spec ne donne aucun chiffre pour ces délais, voir notes/core_geofence.md)

    /// Présence minimale avant de compter une arrivée : 5 minutes.
    static let minimumDwellSeconds: TimeInterval = 5 * 60
    /// Délai de grâce avant de confirmer un départ : 3 minutes.
    static let departureGraceSeconds: TimeInterval = 3 * 60
    /// Au-delà de cette précision (mètres), une arrivée est marquée incertaine : 100 m.
    static let maxTrustedAccuracyMeters: Double = 100
    /// Une ancienne entrée sans sortie ne doit pas bloquer le prochain passage dans ce lieu.
    static let maxOpenMixedVisitSeconds: TimeInterval = 24 * 3600

    private struct PendingArrival {
        let place: DetectionPlace
        var entered: Date
        let accuracy: Double?
        /// Arrivée restaurée après la fin de son délai : un simple tick ne suffit pas, il faut une preuve de présence.
        var needsPresence: Bool = false
        /// La présence n'a pas été suivie en continu : l'arrivée comptée est marquée incertaine.
        var wasInterrupted: Bool = false
    }

    private struct PendingDeparture {
        let place: DetectionPlace
        let exited: Date
    }

    private var pendingArrivals: [UUID: PendingArrival] = [:]
    private var pendingDepartures: [UUID: PendingDeparture] = [:]
    /// Lieux sans session immédiate dont la visite est notée et pas encore terminée.
    private var notedVisits: [UUID: PendingArrival] = [:]
    /// Lieu de la session en cours (nil si aucune). Les sessions manuelles ont un lieu nil mais comptent comme en cours.
    private(set) var runningPlace: DetectionPlace?
    private(set) var isSessionRunning: Bool = false
    /// Début de la session en cours quand elle vient de la détection : elle seule peut être fermée sans avoir vu la sortie.
    private var detectedSince: Date?
    /// Lieux trop proches de celui de la session : y entrer ne prouve pas qu'on l'a quitté.
    private var touchingPlaces: Set<UUID> = []

    init() {}

    /// Garde les heures d'entrée à double usage, y compris avant la fin des cinq minutes de présence.
    var openMixedVisits: [UUID: OpenMixedVisit] {
        var visits: [UUID: OpenMixedVisit] = [:]
        for arrival in pendingArrivals.values where arrival.place.isMixedUse {
            visits[arrival.place.uid] = OpenMixedVisit(entered: arrival.entered, dwellConfirmed: false)
        }
        for arrival in notedVisits.values where arrival.place.isMixedUse {
            visits[arrival.place.uid] = OpenMixedVisit(entered: arrival.entered, dwellConfirmed: true,
                                                       exited: pendingDepartures[arrival.place.uid]?.exited)
        }
        return visits
    }

    mutating func restoreMixedVisits(_ visits: [UUID: OpenMixedVisit], places: [DetectionPlace], now: Date) {
        for place in places where place.isMixedUse {
            guard let visit = visits[place.uid], visit.entered <= now,
                  now.timeIntervalSince(visit.entered) <= Self.maxOpenMixedVisitSeconds else { continue }
            let arrival = PendingArrival(place: place, entered: visit.entered, accuracy: nil)
            if visit.dwellConfirmed {
                notedVisits[place.uid] = arrival
                if let exited = visit.exited, exited >= visit.entered, exited <= now {
                    pendingDepartures[place.uid] = PendingDeparture(place: place, exited: exited)
                }
            } else {
                pendingArrivals[place.uid] = arrival
            }
        }
    }

    mutating func discardMixedVisit(for uid: UUID) {
        if pendingArrivals[uid]?.place.isMixedUse == true { pendingArrivals[uid] = nil }
        if notedVisits[uid]?.place.isMixedUse == true { notedVisits[uid] = nil }
        if pendingDepartures[uid]?.place.isMixedUse == true { pendingDepartures[uid] = nil }
    }

    /// Délais en cours à sauvegarder (hors lieux à double usage).
    var openDelays: OpenDetectionDelays {
        var delays: OpenDetectionDelays = OpenDetectionDelays()
        for arrival in pendingArrivals.values where !arrival.place.isMixedUse {
            delays.arrivals[arrival.place.uid] = OpenDetectionDelays.Arrival(entered: arrival.entered, accuracy: arrival.accuracy,
                                                                            needsPresence: arrival.needsPresence)
        }
        for departure in pendingDepartures.values where !departure.place.isMixedUse {
            delays.departures[departure.place.uid] = departure.exited
        }
        return delays
    }

    /// Reprend les délais sauvegardés. Une arrivée dont le délai s'est terminé pendant que l'app était morte ne compte
    /// qu'avec une preuve : retour « dans la zone » donné par iOS, ou vraie sortie. Jamais de présence inventée.
    /// `runningSince` : début de la session en cours, pour ne pas appliquer un vieux départ à une session démarrée après lui.
    mutating func restoreDelays(_ delays: OpenDetectionDelays, places: [DetectionPlace], runningSince: Date?, now: Date) {
        for place in places where !place.isMixedUse {
            if let saved = delays.arrivals[place.uid], saved.entered <= now,
               now.timeIntervalSince(saved.entered) <= Self.maxOpenMixedVisitSeconds {
                let isLate: Bool = now.timeIntervalSince(saved.entered) >= Self.minimumDwellSeconds
                pendingArrivals[place.uid] = PendingArrival(place: place, entered: saved.entered, accuracy: saved.accuracy,
                                                            needsPresence: isLate || saved.needsPresence,
                                                            wasInterrupted: isLate || saved.needsPresence)
            }
            if let exited = delays.departures[place.uid], let since = runningSince, since <= exited, exited <= now {
                pendingDepartures[place.uid] = PendingDeparture(place: place, exited: exited)
            }
        }
    }

    /// Vrai s'il reste une arrivée restaurée qui attend une preuve de présence.
    func awaitsPresenceProof(for uid: UUID) -> Bool {
        return pendingArrivals[uid]?.needsPresence == true
    }

    /// À appeler avant chaque événement : l'état réel de la base (une session peut avoir été démarrée ou arrêtée à la main,
    /// ou l'app relancée). Le moteur ne devine rien tout seul.
    /// `detectedSince` : début d'une session démarrée par la détection, nil sinon. `touching` : lieux qui touchent le sien.
    mutating func syncRunningSession(isRunning: Bool, place: DetectionPlace?, detectedSince: Date? = nil, touching: Set<UUID> = []) {
        isSessionRunning = isRunning
        runningPlace = isRunning ? place : nil
        self.detectedSince = isRunning ? detectedSince : nil
        touchingPlaces = isRunning ? touching : []
        pendingDepartures = pendingDepartures.filter { _, departure in
            departure.place.isMixedUse || (isRunning && departure.place.uid == runningPlace?.uid)
        }
    }

    /// Vrai s'il reste un délai en cours (utile pour garder le suivi actif le temps nécessaire).
    var hasPendingWork: Bool {
        return pendingArrivals.values.contains(where: { !$0.needsPresence }) || !pendingDepartures.isEmpty
    }

    var placesAwaitingDeparture: [DetectionPlace] { pendingDepartures.values.map(\.place) }

    /// Prochaine date où un tick changerait quelque chose, nil s'il n'y a rien à attendre.
    private func waitsForDeparture(_ arrival: PendingArrival) -> Bool {
        guard isSessionRunning, let left = runningPlace?.uid, left != arrival.place.uid else { return false }
        return pendingDepartures[left] != nil
    }

    func nextDeadline() -> Date? {
        var dates: [Date] = []
        for pending in pendingArrivals.values where !pending.needsPresence && !waitsForDeparture(pending) {
            dates.append(pending.entered.addingTimeInterval(DetectionEngine.minimumDwellSeconds))
        }
        for pending in pendingDepartures.values {
            dates.append(pending.exited.addingTimeInterval(DetectionEngine.departureGraceSeconds))
        }
        return dates.min()
    }

    mutating func handle(_ input: DetectionInput) -> [DetectionDecision] {
        let date: Date
        switch input {
        case .entered(_, let time, _), .exited(_, let time), .presenceVerified(_, let time),
             .absenceVerified(_, let time), .seenAway(_, let time), .tick(let time): date = time
        }
        let cutoff = date.addingTimeInterval(-Self.maxOpenMixedVisitSeconds)
        pendingArrivals = pendingArrivals.filter {
            !($0.value.place.isMixedUse || $0.value.needsPresence) || $0.value.entered >= cutoff
        }
        notedVisits = notedVisits.filter { !$0.value.place.isMixedUse || $0.value.entered >= cutoff }
        switch input {
        case .entered(let place, let date, let accuracy):
            return handleEntered(place: place, date: date, accuracy: accuracy)
        case .exited(let place, let date):
            return handleExited(place: place, date: date)
        case .presenceVerified(let place, let date):
            guard let departure = pendingDepartures[place.uid], date >= departure.exited else { return [] }
            pendingDepartures[place.uid] = nil
            return [.departureCancelled(place: place, date: date)]
        case .absenceVerified(let place, _):
            if awaitsPresenceProof(for: place.uid) { pendingArrivals[place.uid] = nil }
            return []
        case .seenAway(let place, let date):
            // Une sortie déjà vue suit son délai de grâce : son heure est meilleure.
            guard isSessionRunning, runningPlace?.uid == place.uid, let since = detectedSince, date > since,
                  pendingDepartures[place.uid] == nil else { return [] }
            isSessionRunning = false
            runningPlace = nil
            return [.missedDeparture(place: place, elsewhere: nil, seenAt: date)]
        case .tick(let date):
            return handleTick(now: date)
        }
    }

    // MARK: Entrée

    private mutating func handleEntered(place: DetectionPlace, date: Date, accuracy: Double?) -> [DetectionDecision] {
        // Retour dans la zone pendant le délai de grâce : le départ n'a jamais eu lieu.
        if let departure = pendingDepartures[place.uid] {
            if date.timeIntervalSince(departure.exited) < DetectionEngine.departureGraceSeconds {
                pendingDepartures[place.uid] = nil
                return [.departureCancelled(place: place, date: date)]
            }
            // Le délai était fini mais iOS a endormi l'app avant le tick : c'était un vrai départ, puis une nouvelle arrivée.
            let late: [DetectionDecision] = handleTick(now: date)
            return late + handleEntered(place: place, date: date, accuracy: accuracy)
        }
        // Déjà en cours dans ce lieu, ou déjà noté : doublon d'événement.
        if isSessionRunning, let running = runningPlace, running.uid == place.uid {
            return []
        }
        if pendingArrivals[place.uid] != nil || notedVisits[place.uid] != nil {
            // Preuve de présence pour une arrivée restaurée : le prochain tick peut la compter à son heure d'origine.
            pendingArrivals[place.uid]?.needsPresence = false
            return []
        }
        pendingArrivals[place.uid] = PendingArrival(place: place, entered: date, accuracy: accuracy)
        return []
    }

    // MARK: Sortie

    private mutating func handleExited(place: DetectionPlace, date: Date) -> [DetectionDecision] {
        var decisions: [DetectionDecision] = []

        if let arrival = pendingArrivals[place.uid] {
            pendingArrivals[place.uid] = nil
            let dwell: TimeInterval = date.timeIntervalSince(arrival.entered)
            if dwell < DetectionEngine.minimumDwellSeconds {
                return [.ignoreShortVisit(place: place, entered: arrival.entered, exited: date)]
            }
            // Présence suffisante, mais le tick n'est pas passé avant la sortie : on compte l'arrivée maintenant.
            decisions.append(contentsOf: promote(arrival))
        }

        if let noted = notedVisits[place.uid] {
            // Le lieu tel qu'il était à l'arrivée : un contrat ajouté sur place ne fait pas perdre la visite.
            if noted.place.isMixedUse {
                if pendingDepartures[place.uid] == nil {
                    pendingDepartures[place.uid] = PendingDeparture(place: noted.place, exited: date)
                }
            } else {
                notedVisits[place.uid] = nil
            }
            return decisions
        }

        if isSessionRunning, let running = runningPlace, running.uid == place.uid {
            if pendingDepartures[place.uid] == nil {
                pendingDepartures[place.uid] = PendingDeparture(place: place, exited: date)
            }
            return decisions
        }

        if decisions.isEmpty {
            decisions.append(.ignoreExitWithoutEntry(place: place, date: date))
        }
        return decisions
    }

    // MARK: Temps

    private mutating func handleTick(now: Date) -> [DetectionDecision] {
        var decisions: [DetectionDecision] = []

        // Départs d'abord, pour libérer la place avant d'examiner une arrivée dans un autre lieu.
        let departures: [PendingDeparture] = pendingDepartures.values
            .filter { now.timeIntervalSince($0.exited) >= DetectionEngine.departureGraceSeconds }
            .sorted { $0.exited < $1.exited }
        for departure in departures {
            pendingDepartures[departure.place.uid] = nil
            if departure.place.isMixedUse {
                if let arrival = notedVisits.removeValue(forKey: departure.place.uid) {
                    decisions.append(.visitEnded(place: departure.place, entered: arrival.entered, exited: departure.exited))
                }
                continue
            }
            isSessionRunning = false
            runningPlace = nil
            decisions.append(.stopSession(place: departure.place, date: departure.exited))
            decisions.append(.askConfirmation(place: departure.place, bound: .departure, date: departure.exited))
        }

        let arrivals: [PendingArrival] = pendingArrivals.values
            .filter { !$0.needsPresence && now.timeIntervalSince($0.entered) >= DetectionEngine.minimumDwellSeconds }
            .sorted { $0.entered < $1.entered }
        for pending in arrivals {
            // Deux tafs voisins : tu as déjà quitté le premier, l'arrivée au second attend que ce départ soit compté.
            if waitsForDeparture(pending) { continue }
            pendingArrivals[pending.place.uid] = nil
            var arrival: PendingArrival = pending
            if let end = departures.map({ $0.exited }).filter({ $0 < now }).max(), end > arrival.entered { arrival.entered = end }
            decisions.append(contentsOf: promote(arrival))
        }
        return decisions
    }

    // MARK: Arrivée comptée

    private mutating func promote(_ arrival: PendingArrival) -> [DetectionDecision] {
        let place: DetectionPlace = arrival.place
        let left: [DetectionDecision] = closeSessionLeftBehind(by: arrival)
        if !place.createsSessions {
            notedVisits[place.uid] = arrival
            return left + [.noteVisit(place: place, entered: arrival.entered)]
        }
        if isSessionRunning {
            return [.skipBecauseSessionRunning(place: place, date: arrival.entered)]
        }
        isSessionRunning = true
        runningPlace = place
        var uncertain: Bool = arrival.wasInterrupted
        if let accuracy = arrival.accuracy, accuracy > DetectionEngine.maxTrustedAccuracyMeters {
            uncertain = true
        }
        return left + [
            .startSession(place: place, date: arrival.entered, isUncertain: uncertain),
            .askConfirmation(place: place, bound: .arrival, date: arrival.entered)
        ]
    }

    /// Une présence confirmée dans un autre lieu prouve qu'on a quitté celui de la session : iOS a raté la sortie.
    /// Jamais pour une session démarrée à la main, ni pour deux lieux qui se touchent, ni sur une position floue.
    private mutating func closeSessionLeftBehind(by arrival: PendingArrival) -> [DetectionDecision] {
        guard isSessionRunning, let running = runningPlace, running.uid != arrival.place.uid,
              let since = detectedSince, arrival.entered > since, !touchingPlaces.contains(arrival.place.uid),
              (arrival.accuracy ?? 0) <= DetectionEngine.maxTrustedAccuracyMeters else { return [] }
        isSessionRunning = false
        runningPlace = nil
        if let departure = pendingDepartures.removeValue(forKey: running.uid) {
            return [.stopSession(place: running, date: departure.exited),
                    .askConfirmation(place: running, bound: .departure, date: departure.exited)]
        }
        return [.missedDeparture(place: running, elsewhere: arrival.place, seenAt: arrival.entered)]
    }
}
