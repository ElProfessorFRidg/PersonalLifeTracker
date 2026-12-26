import Foundation

/// Créneau de taf prévu, tel que les règles de lieux le lisent.
struct SchedulePlaceShift: Equatable, Identifiable {
    let id: UUID
    let start: Date
    let end: Date
    var placeUID: UUID? = nil
    var employerUID: UUID? = nil
}

/// Journée de cours prévue, du premier au dernier cours.
struct SchedulePlaceClassDay: Equatable {
    let start: Date
    let end: Date
}

/// Ce que l'app sait déjà des horaires : taf prévu, cours prévus, jours sans école, congés.
struct SchedulePlaceContext: Equatable {
    var shifts: [SchedulePlaceShift] = []
    var classDays: [SchedulePlaceClassDay] = []
    /// Jours de semaine en vacances scolaires (début de journée). Vide si le calendrier scolaire est inactif.
    var breakDays: Set<Date> = []
    /// Congés et arrêts : un créneau manqué ces jours-là ne compte pas contre un lieu.
    var absences: [DateInterval] = []

    var isEmpty: Bool { return shifts.isEmpty && classDays.isEmpty && breakDays.isEmpty }
}

/// Combien de créneaux ou de jours de cours prévus se retrouvent dans les passages d'un lieu.
struct SchedulePlaceMatch: Equatable {
    var matched: Int = 0
    var expected: Int = 0
    /// Jours différents parmi ceux qui correspondent.
    var days: Int = 0
    /// Créneaux passés depuis le premier passage, quel que soit leur lieu : de quoi conclure à une absence.
    var known: Int = 0
    var matchedIDs: Set<UUID> = []
    /// Jours de cours retrouvés.
    var classDates: Set<Date> = []

    var ratio: Double { return expected > 0 ? Double(matched) / Double(expected) : 0 }

    /// Assez de preuves pour l'affirmer (voir les seuils de `SchedulePlaceRules`).
    var isSure: Bool {
        if matched >= SchedulePlaceRules.sureMatches && days >= SchedulePlaceRules.sureDays
            && ratio >= SchedulePlaceRules.sureRatio { return true }
        return isSharedSite
    }

    /// Plusieurs sites ou bâtiments : une part plus faible suffit, avec un jour de plus.
    var isSharedSite: Bool {
        return matched >= SchedulePlaceRules.sharedMatches && days >= SchedulePlaceRules.sharedDays
            && ratio >= SchedulePlaceRules.sharedRatio
    }

    /// Un bon indice, pas encore une certitude.
    var isLikely: Bool {
        return matched >= SchedulePlaceRules.likelyMatches && days >= SchedulePlaceRules.likelyMatches
            && ratio >= SchedulePlaceRules.sureRatio
    }
}

/// Croise les passages dans un lieu avec le planning de taf et l'emploi du temps. Pur, Foundation seulement.
enum SchedulePlaceRules {

    // MARK: Seuils

    /// Un lieu est sûr à partir de 3 créneaux qui correspondent, sur 2 jours au moins, et la moitié des créneaux prévus.
    static let sureMatches: Int = 3
    static let sureDays: Int = 2
    static let sureRatio: Double = 0.5
    /// Deux sites : 4 créneaux sur 3 jours et un quart des créneaux suffisent.
    static let sharedMatches: Int = 4
    static let sharedDays: Int = 3
    static let sharedRatio: Double = 0.25
    /// En dessous de 2, on ne dit rien.
    static let likelyMatches: Int = 2

    /// Arrivée au plus tôt avant le créneau.
    static let earlySeconds: TimeInterval = 60 * 60
    /// Départ au plus tard après le créneau (heures en plus).
    static let overtimeSeconds: TimeInterval = 90 * 60
    /// Une des deux bornes doit tomber à moins de 45 min de l'heure prévue.
    static let edgeSeconds: TimeInterval = 45 * 60
    /// Part du créneau passée sur place.
    static let minimumCoverage: Double = 0.7
    /// Coupure : on peut rester sur place entre deux créneaux séparés de moins de 5 h.
    static let splitGapSeconds: TimeInterval = 5 * 3600

    /// Cours : on sort à midi, un cours saute, on change de bâtiment. 40 % de la journée suffisent.
    static let classCoverage: Double = 0.4
    static let classEarlySeconds: TimeInterval = 90 * 60
    static let classLateSeconds: TimeInterval = 150 * 60

    // MARK: Présence pendant un intervalle

    struct Presence: Equatable {
        let arrival: Date
        let departure: Date
        /// Secondes passées sur place pendant l'intervalle.
        let covered: TimeInterval
    }

    /// Présence dans le lieu pendant l'intervalle, nil si aucun passage ne le touche. Les pauses dehors ne comptent pas.
    static func presence(from start: Date, to end: Date, visits: [PlaceVisitObservation]) -> Presence? {
        var arrival: Date? = nil
        var departure: Date? = nil
        var covered: TimeInterval = 0
        var cursor: Date = start
        let touching: [PlaceVisitObservation] = visits.filter { (v: PlaceVisitObservation) -> Bool in
            return v.arrival < end && v.departure > start && v.departure > v.arrival
        }.sorted { (a: PlaceVisitObservation, b: PlaceVisitObservation) -> Bool in return a.arrival < b.arrival }
        for visit in touching {
            if arrival == nil { arrival = visit.arrival }
            departure = max(departure ?? visit.departure, visit.departure)
            let from: Date = max(cursor, visit.arrival)
            let to: Date = min(end, visit.departure)
            if to > from {
                covered += to.timeIntervalSince(from)
                cursor = to
            }
        }
        guard let first = arrival, let last = departure else { return nil }
        return Presence(arrival: first, departure: last, covered: covered)
    }

    // MARK: Créneaux de taf

    /// Vrai si la présence dans le lieu ressemble à ce créneau : arrivée près du début, départ près de la fin.
    static func matches(_ shift: SchedulePlaceShift, visits: [PlaceVisitObservation], shifts: [SchedulePlaceShift]) -> Bool {
        let length: TimeInterval = shift.end.timeIntervalSince(shift.start)
        guard length > 0, let here = presence(from: shift.start, to: shift.end, visits: visits),
              here.covered >= minimumCoverage * length else { return false }
        let bounds: (start: Date, end: Date) = chain(around: shift, arrival: here.arrival, departure: here.departure, shifts: shifts)
        let early: TimeInterval = bounds.start.timeIntervalSince(here.arrival)
        let late: TimeInterval = here.departure.timeIntervalSince(bounds.end)
        if early > earlySeconds || late > overtimeSeconds { return false }
        return abs(early) <= edgeSeconds || abs(late) <= edgeSeconds
    }

    /// Élargit le créneau à ceux de la même coupure quand la personne n'est pas sortie entre les deux.
    static func chain(around shift: SchedulePlaceShift, arrival: Date, departure: Date,
                      shifts: [SchedulePlaceShift]) -> (start: Date, end: Date) {
        var start: Date = shift.start
        var end: Date = shift.end
        let ordered: [SchedulePlaceShift] = shifts.filter { (s: SchedulePlaceShift) -> Bool in return s.end > s.start }
            .sorted { (a: SchedulePlaceShift, b: SchedulePlaceShift) -> Bool in return a.start < b.start }
        for next in ordered where next.end > end && next.start.timeIntervalSince(end) <= splitGapSeconds && next.start < departure {
            if next.start >= start { end = next.end }
        }
        for previous in ordered.reversed() where previous.start < start && start.timeIntervalSince(previous.end) <= splitGapSeconds
            && previous.end > arrival {
            start = previous.start
        }
        return (start: start, end: end)
    }

    /// Créneaux prévus retrouvés dans les passages d'un lieu. Seuls comptent les créneaux passés, depuis le premier passage,
    /// des employeurs vus ici, et jamais ceux rattachés à un autre lieu ni ceux d'un jour de congé.
    static func match(visits: [PlaceVisitObservation], context: SchedulePlaceContext, placeUID: UUID? = nil,
                      now: Date, calendar: Calendar) -> SchedulePlaceMatch {
        var result: SchedulePlaceMatch = SchedulePlaceMatch()
        let arrivals: [Date] = visits.map { (v: PlaceVisitObservation) -> Date in return v.arrival }
        guard let first = arrivals.min() else { return result }
        let since: Date = calendar.startOfDay(for: first)
        let past: [SchedulePlaceShift] = distinct(context.shifts).filter { (s: SchedulePlaceShift) -> Bool in
            return s.end <= now && s.end > since
        }
        result.known = past.filter { (s: SchedulePlaceShift) -> Bool in
            return isExpected(s, placeUID: s.placeUID, absences: context.absences)
        }.count
        var found: [SchedulePlaceShift] = []
        var missed: [SchedulePlaceShift] = []
        for shift in past {
            if matches(shift, visits: visits, shifts: past) { found.append(shift) } else { missed.append(shift) }
        }
        if found.isEmpty {
            result.expected = missed.filter { (s: SchedulePlaceShift) -> Bool in
                return isExpected(s, placeUID: placeUID, absences: context.absences)
            }.count
            return result
        }
        let employers: Set<UUID?> = Set(found.map { (s: SchedulePlaceShift) -> UUID? in return s.employerUID })
        let owed: Int = missed.filter { (s: SchedulePlaceShift) -> Bool in
            return isExpected(s, placeUID: placeUID, absences: context.absences) && employers.contains(s.employerUID)
        }.count
        result.matched = found.count
        result.expected = found.count + owed
        result.days = Set(found.map { (s: SchedulePlaceShift) -> Date in return calendar.startOfDay(for: s.start) }).count
        result.matchedIDs = Set(found.map { (s: SchedulePlaceShift) -> UUID in return s.id })
        return result
    }

    private static func isExpected(_ shift: SchedulePlaceShift, placeUID: UUID?, absences: [DateInterval]) -> Bool {
        if let assigned = shift.placeUID, assigned != placeUID { return false }
        return !absences.contains(where: { (a: DateInterval) -> Bool in return a.start < shift.end && a.end > shift.start })
    }

    /// Un même créneau importé deux fois ne compte qu'une fois.
    static func distinct(_ shifts: [SchedulePlaceShift]) -> [SchedulePlaceShift] {
        var kept: [SchedulePlaceShift] = []
        for shift in shifts where shift.end > shift.start {
            if kept.contains(where: { (k: SchedulePlaceShift) -> Bool in return k.start == shift.start && k.end == shift.end }) { continue }
            kept.append(shift)
        }
        return kept
    }

    /// Passages sans aucun créneau autour (à `earlySeconds` près).
    static func offSchedule(_ visits: [PlaceVisitObservation], shifts: [SchedulePlaceShift]) -> [PlaceVisitObservation] {
        return visits.filter { (v: PlaceVisitObservation) -> Bool in
            return !shifts.contains(where: { (s: SchedulePlaceShift) -> Bool in
                return v.departure > s.start.addingTimeInterval(-earlySeconds) && v.arrival < s.end.addingTimeInterval(earlySeconds)
            })
        }
    }

    // MARK: Cours

    /// Une journée de cours va du premier au dernier cours du jour.
    static func classDays(_ classes: [DateInterval], calendar: Calendar) -> [SchedulePlaceClassDay] {
        var bounds: [Date: SchedulePlaceClassDay] = [:]
        for item in classes where item.duration > 0 {
            let day: Date = calendar.startOfDay(for: item.start)
            let old: SchedulePlaceClassDay = bounds[day] ?? SchedulePlaceClassDay(start: item.start, end: item.end)
            bounds[day] = SchedulePlaceClassDay(start: min(old.start, item.start), end: max(old.end, item.end))
        }
        return bounds.values.sorted { (a: SchedulePlaceClassDay, b: SchedulePlaceClassDay) -> Bool in return a.start < b.start }
    }

    /// Jours de cours retrouvés dans les passages d'un lieu, depuis le premier passage.
    static func classMatch(visits: [PlaceVisitObservation], context: SchedulePlaceContext,
                           now: Date, calendar: Calendar) -> SchedulePlaceMatch {
        var result: SchedulePlaceMatch = SchedulePlaceMatch()
        let arrivals: [Date] = visits.map { (v: PlaceVisitObservation) -> Date in return v.arrival }
        guard let first = arrivals.min() else { return result }
        // Un stage commence quand les cours s'arrêtent : les cours des trois semaines d'avant comptent aussi, ils étaient ailleurs.
        let since: Date = calendar.date(byAdding: .day, value: -21, to: calendar.startOfDay(for: first)) ?? first
        let opened: Date = calendar.startOfDay(for: first)
        for day in context.classDays where day.end <= now && day.start >= since && day.end > day.start {
            let absent: Bool = context.absences.contains(where: { (a: DateInterval) -> Bool in
                return a.start < day.end && a.end > day.start
            })
            if !absent { result.known += 1 }
            if day.start < opened { continue }
            if isClassDay(day, visits: visits) {
                result.matched += 1
                result.expected += 1
                result.classDates.insert(calendar.startOfDay(for: day.start))
            } else if !absent {
                result.expected += 1
            }
        }
        result.days = result.matched
        return result
    }

    /// Internat : on y est pendant presque tous ses cours, sans forcément en sortir le soir. Le lieu doit déjà être une école sur Plans.
    static func boards(visits: [PlaceVisitObservation], context: SchedulePlaceContext, now: Date, calendar: Calendar) -> Bool {
        guard let first = visits.map({ (v: PlaceVisitObservation) -> Date in return v.arrival }).min() else { return false }
        let opened: Date = calendar.startOfDay(for: first)
        let days: [SchedulePlaceClassDay] = context.classDays.filter { (d: SchedulePlaceClassDay) -> Bool in
            return d.start >= opened && d.end <= now && d.end > d.start
                && !context.absences.contains(where: { (a: DateInterval) -> Bool in return a.start < d.end && a.end > d.start })
        }
        let spent: Int = days.filter { (d: SchedulePlaceClassDay) -> Bool in
            guard let here = presence(from: d.start, to: d.end, visits: visits) else { return false }
            return here.covered >= classCoverage * d.end.timeIntervalSince(d.start)
        }.count
        return spent >= sureMatches && Double(spent) >= sureRatio * Double(days.count)
    }

    private static func isClassDay(_ day: SchedulePlaceClassDay, visits: [PlaceVisitObservation]) -> Bool {
        let length: TimeInterval = day.end.timeIntervalSince(day.start)
        guard let here = presence(from: day.start, to: day.end, visits: visits),
              here.covered >= classCoverage * length else { return false }
        let early: TimeInterval = day.start.timeIntervalSince(here.arrival)
        let late: TimeInterval = here.departure.timeIntervalSince(day.end)
        return early <= classEarlySeconds && late <= classLateSeconds
    }

    // MARK: Textes courts, en chiffres

    static func shiftsText(_ match: SchedulePlaceMatch) -> String {
        let plural: Bool = match.matched > 1
        return "\(match.matched) \(plural ? "créneaux" : "créneau") sur \(match.expected) \(plural ? "correspondent" : "correspond")"
    }

    static func classesText(_ match: SchedulePlaceMatch) -> String {
        return "\(match.matched) \(match.matched > 1 ? "jours" : "jour") de cours sur \(match.expected)"
    }
}
