import Foundation

/// Un lieu à ajouter, prêt à afficher : l'endroit où tu es, ou un arrêt repéré.
struct PlaceProposal: Equatable, Identifiable {
    let id: String
    /// Arrêt repéré. Nil pour l'endroit où tu es : son arrêt n'est créé qu'au toucher.
    let stop: DiscoveredPlace?
    let here: PlaceHere?
    let latitude: Double
    let longitude: Double
    /// « Tu y es depuis 14:28 ».
    let presence: String?
    let question: String
    /// Nom et adresse, quand Plans les a donnés.
    let address: String?
    /// Jours, heures et nombre de passages.
    let facts: [String]
    let answers: [PlaceSuggestionAnswer]

    /// Type supposé : une question, jamais une certitude.
    var guess: PlaceSuggestionAnswer? {
        return answers.first { (a: PlaceSuggestionAnswer) -> Bool in return a.isGuess }
    }

    /// Dans une liste : le nom connu, sinon le type supposé.
    var title: String {
        return address ?? guess.map { (a: PlaceSuggestionAnswer) -> String in return "\(a.title) possible" } ?? "Endroit repéré"
    }
}

/// Construit et range les propositions de l'onglet Lieux. Pur, Foundation seulement.
enum PlaceProposalRules {
    static let openQuestion: String = "C'est quoi, cet endroit ?"

    /// L'endroit où tu es d'abord, puis ce qui te manque (domicile, taf, cours), puis le reste dans l'ordre reçu.
    /// `hint` : type que l'heure laisse penser, retenu seulement s'il manque. `hereContext` : ce que Plans a déjà dit de l'endroit où tu es.
    static func proposals(suggestions: [DiscoveredPlace], decisions: [UUID: PlaceKindDecision], here: PlaceHere?, spot: PlaceHereSpot?,
                          hereContext: DiscoveredPlaceContext? = nil, hint: PlaceType?, missing: [PlaceType], now: Date, calendar: Calendar) -> [PlaceProposal] {
        var hereID: UUID? = nil
        if case .suggested(let id)? = spot { hereID = id }
        let hereGuess: PlaceType? = hint.flatMap { (t: PlaceType) -> PlaceType? in return missing.contains(t) ? t : nil }
        var first: [PlaceProposal] = []
        var useful: [PlaceProposal] = []
        var others: [PlaceProposal] = []
        if let place = here, spot == .new {
            first.append(proposal(here: place, guess: hereGuess, context: hereContext, missing: missing, now: now, calendar: calendar))
        }
        for suggestion in suggestions {
            let isHere: Bool = suggestion.id == hereID
            let made: PlaceProposal = proposal(suggestion, decision: decisions[suggestion.id], here: isHere ? here : nil,
                                               hereGuess: isHere ? hereGuess : nil, missing: missing, now: now, calendar: calendar)
            if isHere {
                first.append(made)
            } else if let type = made.guess?.type, missing.contains(type) {
                useful.append(made)
            } else {
                others.append(made)
            }
        }
        return first + useful + others
    }

    /// Lieux qui manquent et qu'aucune proposition ne suppose déjà.
    static func unproposed(_ missing: [OnboardingPlaceSlot], proposals: [PlaceProposal]) -> [OnboardingPlaceSlot] {
        return missing.filter { (slot: OnboardingPlaceSlot) -> Bool in
            return !proposals.contains(where: { (p: PlaceProposal) -> Bool in return p.guess?.type == slot.type })
        }
    }

    private static func question(_ guess: PlaceType?) -> String {
        guard let type = guess, type != .autre else { return openQuestion }
        return PlaceKindClassifier.shortQuestion(type)
    }

    private static func address(_ context: DiscoveredPlaceContext?) -> String? {
        let text: String = [context?.name, context?.address].compactMap { (part: String?) -> String? in return part }.joined(separator: ", ")
        return text.isEmpty ? nil : text
    }

    private static func proposal(here: PlaceHere, guess: PlaceType?, context: DiscoveredPlaceContext?, missing: [PlaceType],
                                 now: Date, calendar: Calendar) -> PlaceProposal {
        return PlaceProposal(id: "ici", stop: nil, here: here, latitude: here.latitude, longitude: here.longitude,
                             presence: PlacePassageText.presence(here, now: now, calendar: calendar), question: question(guess),
                             address: address(context), facts: [], answers: PlaceSuggestionAnswer.answers(for: nil, guess: guess, missing: missing))
    }

    private static func proposal(_ stop: DiscoveredPlace, decision: PlaceKindDecision?, here: PlaceHere?, hereGuess: PlaceType?,
                                 missing: [PlaceType], now: Date, calendar: Calendar) -> PlaceProposal {
        let arrivals: [Date] = PlaceDiscoveryRules.freshArrivals(stop, now: now)
        let habits: String? = PlacePassageText.habits(arrivals: arrivals, visits: PlaceDiscoveryRules.observations(stop, now: now),
                                                      now: now, calendar: calendar)
        let buildings: Int = stop.mergedIDs?.count ?? 1
        let proof: String = [PlacePassageText.count(arrivals, now: now, calendar: calendar), decision?.facts.first,
                             buildings > 1 ? "\(buildings) bâtiments réunis" : nil]
            .compactMap { (part: String?) -> String? in return part }.joined(separator: " · ")
        return PlaceProposal(id: stop.id.uuidString, stop: stop, here: here, latitude: stop.latitude, longitude: stop.longitude,
                             presence: here.map { (h: PlaceHere) -> String in return PlacePassageText.presence(h, now: now, calendar: calendar) },
                             question: question(decision?.leaning ?? hereGuess), address: address(stop.context),
                             facts: [habits, proof.isEmpty ? nil : proof].compactMap { (part: String?) -> String? in return part },
                             answers: PlaceSuggestionAnswer.answers(for: decision, guess: hereGuess, missing: missing))
    }
}

/// Jours et heures de passage, en une ligne chacun.
enum PlacePassageText {
    private static let days: [String] = ["lun.", "mar.", "mer.", "jeu.", "ven.", "sam.", "dim."]
    private static let fullDays: [String] = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
    /// Arrivées assez groupées (environ 1 h 45 d'écart type) pour parler d'une heure habituelle.
    static let steadyHours: Double = 0.9

    /// « Tu y es depuis 14:28 », ou « Arrivée à 14:28 » quand la position n'a pas été relue.
    static func presence(_ here: PlaceHere, now: Date, calendar: Calendar) -> String {
        guard let since = here.since else {
            if let after = here.after { return "Tu y es, arrivée après \(when(after, now: now, calendar: calendar))" }
            // Jamais « Tu y es » sans heure : au pire, celle de la position lue à l'instant.
            return "Tu y es depuis au moins \(when(here.firstSeen ?? now, now: now, calendar: calendar))"
        }
        let clock: String = Formatting.clock(since, calendar: calendar)
        let isToday: Bool = calendar.isDate(since, inSameDayAs: now)
        if here.isSeenNow {
            let time: String = when(since, now: now, calendar: calendar)
            switch here.clue {
            case .exact: return "Tu y es depuis \(time)"
            case .about: return "Tu y es depuis environ \(time)"
            case .atLeast: return "Tu y es depuis au moins \(time)"
            }
        }
        return isToday ? "Arrivée à \(clock)" : "Arrivée hier à \(clock)"
    }

    /// « 14:28 », « hier, 23:05 », « mercredi 23 décembre, 18:20 ».
    private static func when(_ date: Date, now: Date, calendar: Calendar) -> String {
        let clock: String = Formatting.clock(date, calendar: calendar)
        if calendar.isDate(date, inSameDayAs: now) { return clock }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "hier, \(clock)" }
        return "\(DonneesText.day(date, calendar: calendar)), \(clock)"
    }

    /// « Lun., mar. et jeu., vers 08:15, environ 4 h 00 », « Hier, 14:28 à 18:03 ».
    static func habits(arrivals: [Date], visits: [PlaceVisitObservation], now: Date, calendar: Calendar) -> String? {
        guard let first = arrivals.first else { return nil }
        if arrivals.count == 1 {
            let day: String = PlaceFormat.dayLabel(first, now: now, calendar: calendar)
            let clock: String = Formatting.clock(first, calendar: calendar)
            guard let visit = visits.first(where: { (v: PlaceVisitObservation) -> Bool in return v.arrival == first }) else {
                return "\(day), arrivée à \(clock)"
            }
            return "\(day), \(clock) à \(Formatting.clock(visit.departure, calendar: calendar))"
        }
        var parts: [String] = [dayNames(arrivals, calendar: calendar)]
        if let hour = usualClock(arrivals, calendar: calendar) { parts.append("vers \(hour)") }
        if let stay = usualStay(visits, passages: arrivals.count) { parts.append("environ \(stay)") }
        return parts.joined(separator: ", ")
    }

    /// « 5 passages, le dernier hier à 14:28 ». Nil pour un seul passage : sa ligne dit déjà tout.
    static func count(_ arrivals: [Date], now: Date, calendar: Calendar) -> String? {
        guard arrivals.count > 1, let last = arrivals.max() else { return nil }
        let day: String = PlaceFormat.dayLabel(last, now: now, calendar: calendar)
        let lowered: String = day.prefix(1).lowercased() + day.dropFirst()
        return "\(arrivals.count) passages, le dernier \(lowered) à \(Formatting.clock(last, calendar: calendar))"
    }

    private static func dayNames(_ arrivals: [Date], calendar: Calendar) -> String {
        // 0 pour lundi, 6 pour dimanche.
        let found: Set<Int> = Set(arrivals.map { (d: Date) -> Int in return (calendar.component(.weekday, from: d) + 5) % 7 })
        let sorted: [Int] = found.sorted()
        if found.count >= 6 { return "Toute la semaine" }
        if sorted == [0, 1, 2, 3, 4] { return "En semaine" }
        if sorted == [5, 6] { return "Le week-end" }
        if found.count == 1 { return "Le \(fullDays[sorted[0]])" }
        let names: [String] = sorted.map { (i: Int) -> String in return days[i] }
        let list: String = names.dropLast().joined(separator: ", ") + " et " + (names.last ?? "")
        return list.prefix(1).uppercased() + list.dropFirst()
    }

    /// Heure moyenne sur le cadran, au quart d'heure : 23:30 et 00:30 donnent minuit, pas midi. Nil si les heures varient trop.
    private static func usualClock(_ arrivals: [Date], calendar: Calendar) -> String? {
        var x: Double = 0
        var y: Double = 0
        for date in arrivals {
            let parts: DateComponents = calendar.dateComponents([.hour, .minute], from: date)
            let angle: Double = Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) / 1440 * 2 * Double.pi
            x += cos(angle)
            y += sin(angle)
        }
        let count: Double = Double(arrivals.count)
        guard (x * x + y * y).squareRoot() / count >= steadyHours else { return nil }
        let turn: Double = atan2(y, x) / (2 * Double.pi)
        let quarters: Int = Int(((turn < 0 ? turn + 1 : turn) * 96).rounded()) % 96
        return Formatting.clock(minutesFromMidnight: quarters * 15)
    }

    /// Durée médiane au quart d'heure, si au moins la moitié des passages a un départ connu.
    private static func usualStay(_ visits: [PlaceVisitObservation], passages: Int) -> String? {
        guard !visits.isEmpty, visits.count * 2 >= passages else { return nil }
        let minutes: [Double] = visits.map { (v: PlaceVisitObservation) -> Double in return v.duration / 60 }.sorted()
        let middle: Double = minutes[minutes.count / 2]
        return Formatting.duration(minutes: max(15, Int((middle / 15).rounded()) * 15))
    }
}
