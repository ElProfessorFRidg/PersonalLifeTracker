import Foundation

/// Présence observée dans un autre lieu : sert à comparer deux domiciles possibles.
struct PlaceIdentityOther: Equatable {
    /// Vrai pour un lieu déjà enregistré comme domicile.
    var isSavedHome: Bool = false
    var nights: Set<Date> = []
    /// Heures passées sur place, jour et nuit.
    var hours: Double = 0
    /// Jours de cours passés là, d'après l'emploi du temps.
    var classDays: Set<Date> = []
}

/// Nuits passées dans un lieu. Une nuit porte la date de son soir.
struct PlaceIdentityNights: Equatable {
    var nights: Set<Date> = []
    /// Nuits du dimanche au jeudi soir.
    var weekNights: Int = 0
    /// Séjours séparés par au moins 3 nuits ailleurs.
    var stays: Int = 0
    /// Jours écoulés depuis le premier passage.
    var observedDays: Int = 0
    /// On n'y est jamais vu en dehors de la nuit.
    var onlyAtNight: Bool = false
    var hours: Double = 0

    var count: Int { return nights.count }
}

enum PlaceIdentityHome: Equatable {
    /// Pas assez de nuits pour parler de domicile.
    case none
    /// Deux nuits : un indice.
    case few
    case home
    /// Garde alternée ou deux logements : un autre domicile existe.
    case second
    /// Séjour, vacances, nuits chez quelqu'un : on demande.
    case passing
    /// Seulement le vendredi et le samedi soir.
    case weekendOnly
    /// Présence de nuit, mais la vie se passe ailleurs : plutôt un poste de nuit.
    case nightWork
}

/// Reconnaît un domicile à partir des nuits. Pur, Foundation seulement.
enum PlaceIdentityRules {

    // MARK: Seuils

    /// La nuit va de 22 h à 7 h.
    static let nightStartHour: Int = 22
    static let nightEndHour: Int = 7
    /// Au moins 4 h de présence dans la nuit, dont 2 h entre 2 h et 5 h (un bar fermé à 2 h n'est pas une nuit).
    static let minimumNightSeconds: TimeInterval = 4 * 3600
    static let minimumCoreSeconds: TimeInterval = 2 * 3600
    static let homeNights: Int = 3
    /// Second domicile : 5 nuits, dont 3 en semaine, en 2 séjours, et plus d'un tiers des nuits.
    static let secondHomeNights: Int = 5
    static let secondHomeWeekNights: Int = 3
    static let secondHomeStays: Int = 2
    /// Dont une fois 4 nuits de suite : deux nuits par semaine chez quelqu'un ne font pas un domicile.
    static let secondHomeRun: Int = 4
    static let secondHomeShare: Double = 0.35
    /// Au-delà, les nuits ailleurs ne font plus douter du domicile.
    static let clearShare: Double = 0.75
    static let mainShare: Double = 0.6
    static let stayGapNights: Int = 3
    /// Il faut avoir vu au moins une semaine pour dire « seulement le week-end ».
    static let weekendOnlyDays: Int = 7
    /// Sommeil de jour après un poste de nuit : 5 h, commencées dans les 3 h.
    static let daySleepSeconds: TimeInterval = 5 * 3600
    static let daySleepDelay: TimeInterval = 3 * 3600

    // MARK: Nuits

    /// Fenêtre de la nuit qui commence le soir de `day`, et son cœur (2 h à 5 h).
    private static func window(_ day: Date, calendar: Calendar) -> (start: Date, end: Date, coreStart: Date, coreEnd: Date)? {
        var parts: DateComponents = calendar.dateComponents([.year, .month, .day], from: day)
        parts.hour = nightStartHour
        guard let start = calendar.date(from: parts) else { return nil }
        parts.day = (parts.day ?? 1) + 1
        parts.hour = nightEndHour
        guard let end = calendar.date(from: parts) else { return nil }
        let coreStart: Date = end.addingTimeInterval(-5 * 3600)
        let coreEnd: Date = end.addingTimeInterval(-2 * 3600)
        return (start: start, end: end, coreStart: coreStart, coreEnd: coreEnd)
    }

    private static func overlap(_ visit: PlaceVisitObservation, _ start: Date, _ end: Date) -> TimeInterval {
        return max(0, min(visit.departure, end).timeIntervalSince(max(visit.arrival, start)))
    }

    /// Soirs dont la nuit a été passée ici. Un passage qui couvre tout un week-end donne plusieurs nuits.
    static func nights(_ visits: [PlaceVisitObservation], calendar: Calendar) -> Set<Date> {
        var total: [Date: TimeInterval] = [:]
        var core: [Date: TimeInterval] = [:]
        var windows: [Date: (start: Date, end: Date, coreStart: Date, coreEnd: Date)] = [:]
        for visit in visits where visit.departure > visit.arrival {
            // Passage en pleine journée : inutile de chercher une nuit.
            if visit.duration < 14 * 3600 {
                let from: Int = calendar.component(.hour, from: visit.arrival)
                let to: Int = calendar.component(.hour, from: visit.departure)
                if from >= nightEndHour && to < nightStartHour && to >= from { continue }
            }
            guard var day = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: visit.arrival)) else { continue }
            var steps: Int = 0
            while day < visit.departure && steps < 60 {
                steps += 1
                if windows[day] == nil { windows[day] = window(day, calendar: calendar) }
                if let w = windows[day] {
                    total[day, default: 0] += overlap(visit, w.start, w.end)
                    core[day, default: 0] += overlap(visit, w.coreStart, w.coreEnd)
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        var result: Set<Date> = []
        for (day, seconds) in total where seconds >= minimumNightSeconds && (core[day] ?? 0) >= minimumCoreSeconds {
            result.insert(day)
        }
        return result
    }

    static func isNight(_ visit: PlaceVisitObservation, calendar: Calendar) -> Bool {
        if visit.duration < minimumNightSeconds { return false }
        return !nights([visit], calendar: calendar).isEmpty
    }

    /// Nuits d'un lieu. Un poste de nuit retrouvé ici n'est pas une nuit ; un long sommeil juste après un poste de nuit en est une.
    static func summary(visits: [PlaceVisitObservation], shifts: [SchedulePlaceShift], now: Date, calendar: Calendar) -> PlaceIdentityNights {
        var result: PlaceIdentityNights = PlaceIdentityNights()
        let ordered: [PlaceVisitObservation] = visits.filter { (v: PlaceVisitObservation) -> Bool in return v.departure > v.arrival }
            .sorted { (a: PlaceVisitObservation, b: PlaceVisitObservation) -> Bool in return a.arrival < b.arrival }
        guard let first = ordered.first else { return result }
        let worked: [SchedulePlaceShift] = shifts.filter { (s: SchedulePlaceShift) -> Bool in
            return SchedulePlaceRules.matches(s, visits: ordered, shifts: shifts)
        }
        let resting: [PlaceVisitObservation] = ordered.filter { (v: PlaceVisitObservation) -> Bool in
            return !worked.contains(where: { (s: SchedulePlaceShift) -> Bool in return v.arrival < s.end && v.departure > s.start })
        }
        result.nights = nights(resting, calendar: calendar)
        for shift in shifts where !worked.contains(shift) {
            let asVisit: PlaceVisitObservation = PlaceVisitObservation(arrival: shift.start, departure: shift.end, accuracy: 0)
            guard let night = nights([asVisit], calendar: calendar).first else { continue }
            let slept: Bool = resting.contains(where: { (v: PlaceVisitObservation) -> Bool in
                let wait: TimeInterval = v.arrival.timeIntervalSince(shift.end)
                return wait >= 0 && wait <= daySleepDelay && v.duration >= daySleepSeconds
            })
            if slept { result.nights.insert(night) }
        }
        let evenings: [Date] = result.nights.sorted()
        for (index, evening) in evenings.enumerated() {
            if (1...5).contains(calendar.component(.weekday, from: evening)) { result.weekNights += 1 }
            guard index > 0 else { result.stays = 1; continue }
            let apart: Int = calendar.dateComponents([.day], from: evenings[index - 1], to: evening).day ?? 0
            if apart > stayGapNights { result.stays += 1 }
        }
        result.observedDays = calendar.dateComponents([.day], from: calendar.startOfDay(for: first.arrival), to: now).day ?? 0
        result.onlyAtNight = !result.nights.isEmpty && resting.allSatisfy { (v: PlaceVisitObservation) -> Bool in
            let start: Int = calendar.component(.hour, from: v.arrival)
            let end: Int = calendar.component(.hour, from: v.departure)
            return v.duration <= 12 * 3600 && (start >= 20 || start < 3) && end <= 8
        }
        result.hours = ordered.reduce(0) { (sum: Double, v: PlaceVisitObservation) -> Double in return sum + v.duration / 3600 }
        return result
    }

    /// Nuits et heures de chaque lieu, enregistré ou seulement repéré, pour comparer un domicile possible aux autres.
    static func presence(candidates: [DiscoveredPlace], places: [PlaceSnapshot], schedule: SchedulePlaceContext,
                         now: Date, calendar: Calendar) -> [UUID: PlaceIdentityOther] {
        let shifts: [SchedulePlaceShift] = schedule.shifts
        var result: [UUID: PlaceIdentityOther] = [:]
        for candidate in candidates {
            let visits: [PlaceVisitObservation] = PlaceDiscoveryRules.observations(candidate, now: now)
            if visits.isEmpty { continue }
            let seen: PlaceIdentityNights = summary(visits: visits, shifts: shifts, now: now, calendar: calendar)
            result[candidate.id] = PlaceIdentityOther(isSavedHome: false, nights: seen.nights, hours: seen.hours,
                                                      classDays: SchedulePlaceRules.classMatch(visits: visits, context: schedule, now: now, calendar: calendar).classDates)
        }
        for place in places {
            let seen: PlaceIdentityNights = summary(visits: place.visits, shifts: shifts, now: now, calendar: calendar)
            result[place.id] = PlaceIdentityOther(isSavedHome: place.type == .domicile, nights: seen.nights, hours: seen.hours,
                                                  classDays: SchedulePlaceRules.classMatch(visits: place.visits, context: schedule, now: now, calendar: calendar).classDates)
        }
        return result
    }

    /// Nom libre pour un lieu confirmé en un toucher : « Taf », puis la rue si elle est connue, puis « Taf 2 ».
    static func freeName(_ base: String, address: String?, existing: [String]) -> String {
        if PlaceRules.nameIssue(base, existingNames: existing) == nil { return base }
        let street: String = PlaceRules.cleanedName((address ?? "").components(separatedBy: ",").first ?? "")
        if !street.isEmpty {
            let named: String = "\(base), \(street)"
            if PlaceRules.nameIssue(named, existingNames: existing) == nil { return named }
        }
        var number: Int = 2
        while PlaceRules.nameIssue("\(base) \(number)", existingNames: existing) != nil && number < 100 { number += 1 }
        return "\(base) \(number)"
    }

    // MARK: Domicile

    static func home(_ here: PlaceIdentityNights, others: [PlaceIdentityOther]) -> PlaceIdentityHome {
        if here.count < 2 { return .none }
        if here.weekNights == 0 && here.observedDays >= weekendOnlyDays { return .weekendOnly }
        if here.count < homeNights { return .few }

        let savedHome: Bool = others.contains(where: { (o: PlaceIdentityOther) -> Bool in return o.isSavedHome })
        if here.onlyAtNight {
            let busier: Bool = others.contains(where: { (o: PlaceIdentityOther) -> Bool in return o.hours > here.hours * 1.2 })
            if savedHome || busier { return .nightWork }
        }
        let rival: Set<Date> = others.map { (o: PlaceIdentityOther) -> Set<Date> in return o.nights }
            .max { (a: Set<Date>, b: Set<Date>) -> Bool in return a.count < b.count } ?? []
        let stays: Int = max(here.stays, runs(here.nights, against: rival))
        let share: Double = Double(here.count) / Double(max(1, here.count + rival.count))
        let isRegular: Bool = here.count >= secondHomeNights && here.weekNights >= secondHomeWeekNights
            && stays >= secondHomeStays && share >= secondHomeShare && longestRun(here.nights, against: rival) >= secondHomeRun
        if savedHome { return isRegular ? .second : .passing }
        if rival.count < homeNights { return .home }
        if share >= clearShare { return .home }
        // Partage serré : il faut plusieurs séjours, et une majorité nette ou une vraie semaine sur place.
        let isMain: Bool = share >= mainShare || (share >= 0.5 && longestRun(here.nights, against: rival) >= secondHomeRun)
        if stays >= secondHomeStays && isMain { return .home }
        return isRegular ? .second : .passing
    }

    /// Nombre de séjours ici, coupés à chaque fois par au moins une nuit dans l'autre lieu.
    static func runs(_ here: Set<Date>, against rival: Set<Date>) -> Int {
        var count: Int = 0
        var wasHere: Bool = false
        for night in here.union(rival).sorted() {
            let isHere: Bool = here.contains(night)
            if isHere && !wasHere { count += 1 }
            wasHere = isHere
        }
        return count
    }

    /// Plus longue suite de nuits ici, sans nuit dans l'autre lieu ni trou de plus d'un soir.
    static func longestRun(_ here: Set<Date>, against rival: Set<Date>) -> Int {
        var longest: Int = 0
        var current: Int = 0
        var last: Date? = nil
        for night in here.union(rival).sorted() {
            if !here.contains(night) { current = 0; last = nil; continue }
            if let before = last, night.timeIntervalSince(before) > 2.5 * 86400 { current = 0 }
            current += 1
            last = night
            longest = max(longest, current)
        }
        return longest
    }

    static func nightsText(_ here: PlaceIdentityNights, others: [PlaceIdentityOther]) -> String {
        let rival: Int = others.map { (o: PlaceIdentityOther) -> Int in return o.nights.count }.max() ?? 0
        if rival >= homeNights { return "\(here.count) nuits sur \(here.count + rival)" }
        return here.count > 1 ? "\(here.count) nuits" : "\(here.count) nuit"
    }
}

// MARK: Passages dans les lieux enregistrés

/// Passages gardés pour les lieux enregistrés (nuits au domicile, présence au taf). Local, 45 jours, jamais sauvegardé ailleurs.
struct PlaceIdentityHistory: Codable, Equatable {
    static let maxVisits: Int = 80

    private(set) var visits: [String: [PlaceVisitObservation]] = [:]

    func observations(_ placeID: UUID) -> [PlaceVisitObservation] {
        return visits[placeID.uuidString] ?? []
    }

    /// Passages d'un lieu : ceux de ses sessions, plus ceux que les sessions ne couvrent pas (nuits, courses).
    func merged(with sessions: [PlaceVisitObservation], placeID: UUID) -> [PlaceVisitObservation] {
        let extra: [PlaceVisitObservation] = observations(placeID).filter { (v: PlaceVisitObservation) -> Bool in
            return !sessions.contains(where: { (s: PlaceVisitObservation) -> Bool in
                return s.arrival < v.departure && v.arrival < s.departure
            })
        }
        return (sessions + extra).sorted { (a: PlaceVisitObservation, b: PlaceVisitObservation) -> Bool in return a.arrival < b.arrival }
    }

    mutating func record(placeID: UUID, visit: PlaceVisitObservation, now: Date) {
        guard visit.departure > visit.arrival, visit.departure <= now else { return }
        let cutoff: Date = now.addingTimeInterval(-PlaceDiscoveryRules.history)
        var list: [PlaceVisitObservation] = observations(placeID).filter { (v: PlaceVisitObservation) -> Bool in return v.arrival >= cutoff }
        if visit.arrival >= cutoff {
            // iOS peut livrer deux fois le même arrêt, ou en deux morceaux qui se recouvrent.
            var merged: PlaceVisitObservation = visit
            for old in list where old.arrival <= merged.departure && merged.arrival <= old.departure {
                merged = PlaceVisitObservation(arrival: min(old.arrival, merged.arrival), departure: max(old.departure, merged.departure),
                                               accuracy: min(old.accuracy, merged.accuracy))
            }
            list.removeAll { (v: PlaceVisitObservation) -> Bool in return v.arrival <= merged.departure && merged.arrival <= v.departure }
            list.append(merged)
        }
        list.sort { (a: PlaceVisitObservation, b: PlaceVisitObservation) -> Bool in return a.arrival < b.arrival }
        visits[placeID.uuidString] = Array(list.suffix(PlaceIdentityHistory.maxVisits))
    }

    /// Oublie les lieux supprimés.
    mutating func keepOnly(_ ids: Set<UUID>) {
        let names: Set<String> = Set(ids.map { (id: UUID) -> String in return id.uuidString })
        visits = visits.filter { (entry: (key: String, value: [PlaceVisitObservation])) -> Bool in return names.contains(entry.key) }
    }
}
