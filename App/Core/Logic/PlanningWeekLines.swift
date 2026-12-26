import Foundation

/// Une ligne de la semaine : ce qui était prévu et ce qui s'est vraiment passé. Pur.
struct PlanningWeekLine: Equatable, Identifiable {
    enum State: Equatable {
        /// À venir, ou cours de l'emploi du temps.
        case plain
        case running
        /// Détectée, pas encore confirmée.
        case toConfirm
        /// Taf passé, rien de noté.
        case missed
        /// Tu as répondu que tu n'y étais pas.
        case skipped
        case done
    }

    let id: String
    let activity: ActivityType
    let start: Date
    /// Nil : session en cours.
    let end: Date?
    var shiftID: UUID? = nil
    var sessionID: UUID? = nil
    var placeID: UUID? = nil
    /// Matières d'une journée de cours, dans l'ordre et sans répétition.
    var titles: [String] = []
    let state: State
    let minutes: Int
    /// Le créneau prévu de cette session.
    var planned: DateInterval? = nil
    /// Fait moins prévu.
    var gapMinutes: Int? = nil
    /// Arrivée et départ mesurés par la position, quand ils ne sont pas déjà les heures de la ligne.
    var seen: DateInterval? = nil
    /// Les heures de la ligne viennent de la position.
    var isDetected: Bool = false
    var isConflict: Bool = false

    /// Attend une réponse : un toucher la compte comme faite.
    var isWaiting: Bool { return state == .missed || state == .toConfirm }

    /// Ce qui reste à faire sur cette ligne : à venir, ou la fin prévue d'une session en cours.
    func minutesLeft(_ now: Date) -> Int {
        let slot: DateInterval?
        switch state {
        case .plain: slot = end.map { DateInterval(start: start, end: max(start, $0)) }
        case .running: slot = planned
        default: slot = nil
        }
        guard let known = slot else { return 0 }
        return max(0, Int(known.end.timeIntervalSince(max(known.start, now))) / 60)
    }

    /// Minutes de taf sans réponse. Un service en cours que rien ne pointe compte ce qui est déjà passé : le total de la semaine ne bouge pas.
    func unsureMinutes(_ now: Date) -> Int {
        if activity != .work { return 0 }
        if isWaiting { return minutes }
        return state == .plain && sessionID == nil && start < now ? max(0, minutes - minutesLeft(now)) : 0
    }

    /// La durée n'est pas celle des heures affichées : heures arrondies, pause ou écart avec le planning.
    var isRecounted: Bool {
        guard state != .running, let end = end else { return false }
        let shown: DateInterval = planned ?? DateInterval(start: start, end: max(start, end))
        return Int(shown.duration) / 60 != minutes
    }
}

struct PlanningWeekDay: Equatable, Identifiable {
    let day: Date
    let lines: [PlanningWeekLine]

    var id: Date { return day }
}

enum PlanningWeekLines {
    /// Toute la semaine, jour par jour (7 jours, vides compris). Un créneau fait n'apparaît qu'une fois, avec ses heures réelles.
    /// Les cours d'une même journée tiennent sur une ligne. `skipped` : clés de `PlannedWorkDismissals`.
    /// `onlyWorkPlace` : ton seul lieu de taf, pour un créneau noté sans lieu.
    static func days(week: DateInterval, busy: [PlanningBusy], sessions: [SessionFact], visits: (UUID) -> [PlaceVisitObservation],
                     skipped: Set<String>, conflictIDs: Set<UUID>, onlyWorkPlace: UUID? = nil, base: CalculationBase, now: Date, calendar: Calendar) -> [PlanningWeekDay] {
        var lines: [PlanningWeekLine] = sessions.filter { $0.start < week.end && ($0.end ?? now) > week.start }.map {
            line($0, sessions: sessions, busy: busy, visits: visits, base: base, now: now, calendar: calendar)
        }
        var lessons: [PlanningBusy] = []
        for slot in busy where slot.end > week.start && slot.start < week.end {
            let isMet: Bool = sessions.contains(where: { (s: SessionFact) -> Bool in
                s.activity == slot.activity && ShiftChain.meets(s.start, s.end ?? max(now, s.start.addingTimeInterval(60)), slot.start, slot.end)
            })
            if isMet { continue }
            if slot.activity == .education {
                lessons.append(slot)
            } else {
                lines.append(line(slot, placeID: slot.placeID ?? (slot.activity == .work ? onlyWorkPlace : nil), visits: visits, skipped: skipped,
                                  conflictIDs: conflictIDs, now: now))
            }
        }
        lines += classDays(lessons, calendar: calendar)
        let days: [Date] = PlanningRules.days(ofWeekStarting: week.start, calendar: calendar)
        return days.indices.map { (index: Int) -> PlanningWeekDay in
            let day: Date = days[index]
            let next: Date = index + 1 < days.count ? days[index + 1] : week.end
            let mine: [PlanningWeekLine] = lines.filter { (l: PlanningWeekLine) -> Bool in
                let start: Date = max(l.start, week.start)
                return start >= day && start < next
            }
            return PlanningWeekDay(day: day, lines: mine.sorted { $0.start < $1.start })
        }
    }

    /// Arrivée et départ mesurés pendant ce créneau. Nil si la position n'en couvre pas la moitié, ou si tu n'as pas bougé de la journée.
    static func seen(start: Date, end: Date, visits: [PlaceVisitObservation]) -> DateInterval? {
        guard end > start, let here = SchedulePlaceRules.presence(from: start, to: end, visits: visits),
              here.covered * 2 >= end.timeIntervalSince(start), here.departure > here.arrival,
              here.departure.timeIntervalSince(here.arrival) <= 16 * 3600 else { return nil }
        return DateInterval(start: here.arrival, end: here.departure)
    }

    private static func line(_ s: SessionFact, sessions: [SessionFact], busy: [PlanningBusy], visits: (UUID) -> [PlaceVisitObservation],
                             base: CalculationBase, now: Date, calendar: Calendar) -> PlanningWeekLine {
        let minutes: Int = SessionDurations.shown(s.countedMinutes(base: base, now: now, calendar: calendar), exact: s.exactMinutes(now: now), activity: s.activity)
        let match: PlannedMatch? = PlanningEditRules.match(session: s, minutes: minutes, sessions: sessions, busy: busy)
        let state: PlanningWeekLine.State = s.end == nil ? .running : (s.isConfirmed ? .done : .toConfirm)
        // En cours : le créneau d'aujourd'hui, pour dire jusqu'à quand.
        let current: PlanningBusy? = s.end != nil ? nil : busy.first(where: { (b: PlanningBusy) -> Bool in
            b.activity == s.activity && ShiftChain.meets(s.start, max(now, s.start.addingTimeInterval(60)), b.start, b.end)
        })
        let planned: DateInterval? = match.map { DateInterval(start: $0.start, end: $0.end) } ?? current.map { DateInterval(start: $0.start, end: $0.end) }
        let isDetected: Bool = s.source == .gps
        var measured: DateInterval? = nil
        if !isDetected, let end = s.end, let place = s.placeID { measured = seen(start: s.start, end: end, visits: visits(place)) }
        if let found = measured, isSame(found.start, s.start), isSame(found.end, s.end ?? now) { measured = nil }
        return PlanningWeekLine(id: "s\(s.id.uuidString)", activity: s.activity, start: s.start, end: s.end, shiftID: match?.shiftID ?? current?.shiftID,
                                sessionID: s.id, placeID: s.placeID, state: state, minutes: minutes, planned: planned,
                                gapMinutes: match?.differenceMinutes, seen: measured, isDetected: isDetected)
    }

    private static func isSame(_ a: Date, _ b: Date) -> Bool {
        return abs(a.timeIntervalSince(b)) < 60
    }

    private static func line(_ slot: PlanningBusy, placeID: UUID?, visits: (UUID) -> [PlaceVisitObservation], skipped: Set<String>,
                             conflictIDs: Set<UUID>, now: Date) -> PlanningWeekLine {
        var state: PlanningWeekLine.State = .plain
        if slot.activity == .work && slot.end <= now {
            let key: String? = slot.shiftID.map { PlannedWorkDismissals.id(shift: $0, start: slot.start, end: slot.end) }
            state = key.map { skipped.contains($0) } ?? false ? .skipped : .missed
        }
        let measured: DateInterval? = slot.end <= now ? placeID.flatMap { seen(start: slot.start, end: slot.end, visits: visits($0)) } : nil
        return PlanningWeekLine(id: "p\(slot.shiftID?.uuidString ?? "\(slot.start.timeIntervalSince1970)")", activity: slot.activity,
                                start: slot.start, end: slot.end, shiftID: slot.shiftID, placeID: placeID,
                                titles: slot.activity == .work ? [] : [slot.title], state: state,
                                minutes: Int(slot.end.timeIntervalSince(slot.start)) / 60, seen: measured,
                                isConflict: slot.shiftID.map { conflictIDs.contains($0) } ?? false)
    }

    /// « 08:00 à 17:00, Maths, Anglais » : une ligne par journée. Un seul cours garde son créneau, pour l'ouvrir.
    private static func classDays(_ lessons: [PlanningBusy], calendar: Calendar) -> [PlanningWeekLine] {
        let byDay: [Date: [PlanningBusy]] = Dictionary(grouping: lessons, by: { calendar.startOfDay(for: $0.start) })
        return byDay.compactMap { (entry: (key: Date, value: [PlanningBusy])) -> PlanningWeekLine? in
            let list: [PlanningBusy] = entry.value.sorted { $0.start < $1.start }
            guard let first = list.first, let end = list.map({ $0.end }).max() else { return nil }
            var titles: [String] = []
            for lesson in list where !titles.contains(lesson.title) { titles.append(lesson.title) }
            let minutes: Int = list.reduce(0) { (sum: Int, b: PlanningBusy) -> Int in sum + Int(b.end.timeIntervalSince(b.start)) / 60 }
            return PlanningWeekLine(id: "c\(entry.key.timeIntervalSince1970)", activity: .education, start: first.start, end: end,
                                    shiftID: list.count == 1 ? first.shiftID : nil, placeID: list.count == 1 ? first.placeID : nil,
                                    titles: titles, state: .plain, minutes: minutes)
        }
    }

    /// « Maths, Anglais et 3 autres ».
    static func subjects(_ titles: [String]) -> String {
        if titles.count <= 3 { return titles.joined(separator: ", ") }
        return titles.prefix(2).joined(separator: ", ") + " et \(titles.count - 2) autres"
    }
}
