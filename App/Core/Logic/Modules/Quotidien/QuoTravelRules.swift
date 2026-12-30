import Foundation

/// Trajet observé entre deux lieux : de la fin d'une session au début de la suivante.
struct QuoTrip: Equatable {
    let fromID: UUID
    let toID: UUID
    let departure: Date
    let minutes: Int
}

struct QuoRoute: Identifiable, Equatable {
    let fromID: UUID
    let toID: UUID
    let minutes: [Int]

    var id: String { return "\(fromID.uuidString)-\(toID.uuidString)" }
    var median: Int { return QuoText.median(minutes) ?? 0 }
    var shortest: Int { return minutes.min() ?? 0 }
    var longest: Int { return minutes.max() ?? 0 }
}

enum QuoTravelRules {
    /// Au-delà, ce n'est plus un trajet mais une pause au milieu (choix de l'app).
    static let maxTripMinutes: Int = 90
    /// Trajets comparables avant de proposer une marge (spec 104 : 8).
    static let minimumSample: Int = 8

    static func trips(facts: AppFacts) -> [QuoTrip] {
        var result: [QuoTrip] = []
        for (a, b) in zip(facts.sessions, facts.sessions.dropFirst()) {
            guard let end = a.end, let from = a.placeID, let to = b.placeID, from != to else { continue }
            // Une heure de planning n'est pas une heure observée.
            if a.source == .planning || b.source == .planning { continue }
            let minutes: Int = Int((b.start.timeIntervalSince(end) / 60).rounded())
            if minutes < 1 || minutes > maxTripMinutes { continue }
            result.append(QuoTrip(fromID: from, toID: to, departure: end, minutes: minutes))
        }
        return result
    }

    /// Un trajet par sens, les plus fréquents d'abord.
    static func routes(facts: AppFacts) -> [QuoRoute] {
        var grouped: [String: QuoRoute] = [:]
        for t in trips(facts: facts) {
            let key: String = "\(t.fromID.uuidString)-\(t.toID.uuidString)"
            let before: [Int] = grouped[key]?.minutes ?? []
            grouped[key] = QuoRoute(fromID: t.fromID, toID: t.toID, minutes: before + [t.minutes])
        }
        return grouped.values.sorted { (a: QuoRoute, b: QuoRoute) -> Bool in
            if a.minutes.count != b.minutes.count { return a.minutes.count > b.minutes.count }
            return a.id < b.id
        }
    }

    /// Marge conseillée : la marge par défaut plus l'écart entre le trajet réel et l'estimation. nil sans assez de trajets.
    static func suggestedMargin(route: QuoRoute, estimateMinutes: Int) -> Int? {
        guard route.minutes.count >= minimumSample else { return nil }
        let wanted: Int = TravelDepartureRules.defaultMarginMinutes + route.median - estimateMinutes
        return min(max(wanted, 0), TravelDepartureRules.maxMarginMinutes)
    }

    // MARK: Je rentre (section 37)

    /// Lieu de départ : la session en cours, sinon la dernière finie depuis moins de 3 h.
    static func currentPlace(facts: AppFacts, now: Date) -> PlaceFact? {
        if let running = facts.running { return facts.place(running.placeID) }
        guard let last = facts.sessions.last, let end = last.end, now.timeIntervalSince(end) < 3 * 3600 else { return nil }
        return facts.place(last.placeID)
    }

    static func home(facts: AppFacts) -> PlaceFact? {
        return facts.places.first(where: { $0.type == .domicile })
    }

    /// Encore au taf ou en cours : l'heure de fin prévue si elle est dans plus de dix minutes. Nil : tu pars maintenant.
    static func leaving(facts: AppFacts, now: Date, calendar: Calendar) -> Date? {
        guard let s = facts.running, let end = DaySummary.plannedEnd(sessionStart: s.start, activity: s.activity, shifts: facts.shifts, now: now),
              end > now.addingTimeInterval(600) else { return nil }
        return end
    }

    /// Le trajet que l'app t'a vu faire, dès trois fois. Il vaut mieux qu'une carte.
    static func measured(from: UUID?, to: UUID?, facts: AppFacts) -> Int? {
        guard let from = from, let to = to, let route = routes(facts: facts).first(where: { $0.fromID == from && $0.toID == to }),
              route.minutes.count >= 3 else { return nil }
        return route.median
    }

    static func homeMessage(minutes: Int, now: Date, leaving: Date? = nil, calendar: Calendar) -> String {
        let arrival: Date = (leaving ?? now).addingTimeInterval(Double(minutes) * 60)
        let start: String = leaving.map { "Je finis à \(Formatting.clock($0, calendar: calendar))" } ?? "J'ai fini"
        return "\(start), j'arrive vers \(Formatting.clock(arrival, calendar: calendar)) (environ \(Formatting.duration(minutes: minutes)))."
    }

    static func straightLineMinutes(from: PlaceFact, to: PlaceFact, mode: TravelMode) -> Int {
        let meters: Double = TravelDepartureRules.straightLineMeters(fromLatitude: from.latitude, fromLongitude: from.longitude,
                                                                     toLatitude: to.latitude, toLongitude: to.longitude)
        return max(1, TravelDepartureRules.minutesCeil(TravelDepartureRules.straightLineSeconds(meters: meters, mode: mode)))
    }
}

// MARK: Trace de retard (section 105)

struct QuoDelay: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var date: Date
    /// "" si non précisée.
    var cause: String = ""
    var expectedArrival: Date? = nil
    /// Début du créneau concerné, s'il est connu.
    var shiftStart: Date? = nil
}

enum QuoDelayRules {
    static let causes: [String] = ["Transport", "Trafic", "Panne", "Autre"]

    /// Créneau concerné : le prochain dans les 3 h, ou celui commencé depuis moins de 2 h.
    static func shift(facts: AppFacts, now: Date, calendar: Calendar = Calendar.current) -> ShiftFact? {
        return facts.withoutLeaveShifts(calendar: calendar).shifts.first(where: { (s: ShiftFact) -> Bool in
            s.start > now.addingTimeInterval(-2 * 3600) && s.start <= now.addingTimeInterval(3 * 3600) && s.end > now
        })
    }

    /// Tu y es déjà : la session en cours du créneau. Plus rien à prévoir, l'heure d'arrivée est connue.
    static func arrived(facts: AppFacts, now: Date) -> Date? {
        guard let running = facts.running, let shift = shift(facts: facts, now: now),
              running.activity == shift.activity, running.start > shift.start.addingTimeInterval(-2 * 3600) else { return nil }
        return running.start
    }

    /// Ton trajet habituel vers le lieu du créneau, arrondi aux cinq minutes du dessus. nil si l'app ne t'y a jamais vu aller.
    static func usualMinutes(facts: AppFacts, now: Date) -> Int? {
        guard let place = shift(facts: facts, now: now)?.placeID,
              let route = QuoTravelRules.routes(facts: facts).first(where: { $0.toID == place }) else { return nil }
        return min(180, max(5, (route.median + 4) / 5 * 5))
    }

    /// Durées à toucher, avec ton trajet habituel à sa place.
    static func choices(usual: Int?) -> [Int] {
        return Array(Set([5, 10, 15, 20, 30, 45, 60] + (usual.map { [$0] } ?? []))).sorted()
    }

    /// « 25 min de retard », « À l'heure » si tu arrives avant le début. nil sans créneau.
    static func lateText(arrival: Date, shiftStart: Date?) -> String? {
        guard let start = shiftStart else { return nil }
        let minutes: Int = Int((arrival.timeIntervalSince(start) / 60).rounded())
        return minutes <= 0 ? "À l'heure" : "\(Formatting.duration(minutes: minutes)) de retard"
    }

    /// Un seul retard par créneau : le corriger remplace le premier.
    static func noting(_ new: QuoDelay, in delays: [QuoDelay]) -> [QuoDelay] {
        let others: [QuoDelay] = delays.filter { $0.shiftStart == nil || $0.shiftStart != new.shiftStart }
        return [new] + others
    }

    /// Déjà noté pour ce créneau.
    static func isNoted(_ shift: ShiftFact, in delays: [QuoDelay]) -> Bool { return delays.contains { $0.shiftStart == shift.start } }

    static func because(_ cause: String) -> String {
        switch cause {
        case "Transport": return " à cause des transports"
        case "Trafic": return " à cause du trafic"
        case "Panne": return " à cause d'une panne"
        default: return ""
        }
    }

    /// L'heure d'arrivée annoncée : le retard part du début du créneau, ou de maintenant si cette heure est déjà passée.
    static func arrival(start: Date, delay: Int, now: Date) -> Date {
        let late: TimeInterval = Double(delay) * 60
        let planned: Date = start.addingTimeInterval(late)
        return planned > now ? planned : now.addingTimeInterval(late)
    }

    /// Le retard proposé : ton trajet s'il est connu, sinon dix minutes à partir de maintenant.
    static func proposed(facts: AppFacts, now: Date) -> Int {
        if let known = likelyLate(facts: facts, now: now) { return known }
        let elapsed: Double = shift(facts: facts, now: now).map { max(0, now.timeIntervalSince($0.start) / 60) } ?? 0
        return min(180, (Int(elapsed.rounded(.up)) + 14) / 5 * 5)
    }

    /// Le retard probable si tu pars maintenant, aux cinq minutes du dessus. nil si ton trajet n'est pas connu ou si tu seras à l'heure.
    static func likelyLate(facts: AppFacts, now: Date) -> Int? {
        guard let start = shift(facts: facts, now: now)?.start, let travel = usualMinutes(facts: facts, now: now) else { return nil }
        let minutes: Int = Int((now.addingTimeInterval(Double(travel) * 60).timeIntervalSince(start) / 60).rounded(.up))
        return minutes <= 0 ? nil : min(180, (minutes + 4) / 5 * 5)
    }
}
