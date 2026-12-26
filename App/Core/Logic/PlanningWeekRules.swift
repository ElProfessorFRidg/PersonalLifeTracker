import Foundation

/// Une plage occupée de la semaine : taf, cours ou autre créneau prévu.
struct PlanningBusy: Equatable {
    /// Créneau du planning d'origine, nil pour un cours de l'emploi du temps.
    var shiftID: UUID? = nil
    let start: Date
    let end: Date
    let activity: ActivityType
    var placeID: UUID? = nil
    /// « Taf », « Maths ».
    let title: String
}

/// Un morceau dessiné dans la grille. Un créneau de nuit en donne deux, un par jour.
struct PlanningWeekPiece: Equatable {
    /// 0 = lundi.
    let day: Int
    let startHour: Double
    let endHour: Double
    /// Bornes du créneau entier, pour le libellé lu.
    let start: Date
    let end: Date
    let activity: ActivityType
    /// Faux : fait et confirmé.
    let isPlanned: Bool
    let isConflict: Bool
    /// Taf passé, rien de noté.
    var isMissed: Bool = false
}

/// Un créneau de taf posé sur un cours ou sur un autre taf.
struct PlanningClash: Equatable, Identifiable {
    /// Le taf à déplacer.
    let shift: ShiftFact
    /// Ce qui est en face, dans l'ordre.
    let others: [PlanningBusy]
    /// Minutes en double.
    let minutes: Int

    var id: UUID { return shift.id }
    var withClass: Bool { return others.contains(where: { $0.activity == .education }) }
    /// Clé d'un conflit de cours déjà réglé, la même que `ClassWorkConflict.id`.
    var settledKey: String { return "\(shift.id.uuidString)-\(Int(shift.start.timeIntervalSince1970))" }
}

/// Un horaire proposé pour sortir d'un conflit : même durée, même jour.
struct PlanningMove: Equatable, Identifiable {
    enum Direction: String {
        case later
        case earlier
    }

    let direction: Direction
    let start: Date
    let end: Date
    /// Trajet laissé avec le créneau voisin. 0 et `isTravelKnown` faux : trajet jamais mesuré.
    let travelMinutes: Int
    let isTravelKnown: Bool

    var id: String { return direction.rawValue }
}

/// Le taf de la semaine contre le contrat (correction 7) : « reste » ou « dépasse de », jamais les deux.
struct PlanningContractBalance: Equatable {
    enum Gap: Equatable {
        /// Heures du contrat pas encore faites.
        case remaining(Int)
        /// Fait plus prévu, au-dessus du contrat.
        case over(Int)
    }

    let doneMinutes: Int
    /// Prévu et pas encore fait.
    let plannedMinutes: Int
    let contractMinutes: Int
    /// Congé, ou contrat commencé en cours de semaine : ce qui manque n'est pas à faire.
    var isLackExcused: Bool = false

    var gap: Gap? {
        let total: Int = doneMinutes + plannedMinutes
        if total > contractMinutes { return .over(total - contractMinutes) }
        if isLackExcused { return nil }
        return .remaining(contractMinutes - doneMinutes)
    }
}

/// Règles pures de la semaine du Planning : grille, conflits et horaires proposés.
enum PlanningWeekRules {
    /// Une proposition ne commence jamais avant cette heure (choix de l'app).
    static let earliestHour: Int = 6
    /// Les propositions tombent sur un multiple de 5 minutes.
    static let stepSeconds: TimeInterval = 300

    // MARK: Titre

    /// « 4 au 10 janvier », « 28 déc. au 3 janvier », « 1er au 7 mars ».
    static func shortTitle(weekStart: Date, calendar: Calendar) -> String {
        let last: Date = calendar.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        let from: String = dayNumber(weekStart, calendar: calendar)
        let to: String = "\(dayNumber(last, calendar: calendar)) \(monthName(last, calendar: calendar))"
        if calendar.component(.month, from: weekStart) == calendar.component(.month, from: last) {
            return "\(from) au \(to)"
        }
        // À cheval sur deux mois, le premier s'abrège : le titre tient sur la ligne.
        return "\(from) \(Formatting.formatter("MMM", calendar: calendar).string(from: weekStart)) au \(to)"
    }

    private static func dayNumber(_ date: Date, calendar: Calendar) -> String {
        let n: Int = calendar.component(.day, from: date)
        return n == 1 ? "1er" : "\(n)"
    }

    private static func monthName(_ date: Date, calendar: Calendar) -> String {
        return Formatting.formatter("MMMM", calendar: calendar).string(from: date)
    }

    // MARK: Occupations

    /// Un créneau de taf posé un jour de congé ne compte plus : ni prévu, ni conflit. Un congé chez un autre employeur ne le touche pas.
    static func isOnLeave(_ shift: ShiftFact, leaves: [LeaveFact], calendar: Calendar) -> Bool {
        if shift.activity != .work { return false }
        return leaves.contains(where: { (l: LeaveFact) -> Bool in
            if let own = shift.employerID, let other = l.employerID, own != other { return false }
            return PlanningRules.leaveCovers(day: shift.start, startDay: l.startDay, endDay: l.endDay, calendar: calendar)
        })
    }

    /// Tout ce qui est prévu : créneaux du planning, puis cours. `classes` contient déjà les cours saisis au planning.
    static func busy(shifts: [ShiftFact], classes: [ClassSlot], leaves: [LeaveFact], calendar: Calendar) -> [PlanningBusy] {
        var result: [PlanningBusy] = []
        for s in shifts where s.end > s.start {
            if isOnLeave(s, leaves: leaves, calendar: calendar) { continue }
            let asClass: Bool = classes.contains(where: { $0.start == s.start && $0.end == s.end })
            if s.activity == .education && asClass { continue }
            result.append(PlanningBusy(shiftID: s.id, start: s.start, end: s.end, activity: s.activity, placeID: s.placeID,
                                       title: s.activity == .personal && !s.note.isEmpty ? s.note : s.activity.title))
        }
        for c in classes where c.end > c.start {
            let own: ShiftFact? = shifts.first(where: { $0.activity == .education && $0.start == c.start && $0.end == c.end })
            result.append(PlanningBusy(shiftID: own?.id, start: c.start, end: c.end, activity: .education, placeID: c.placeUID,
                                       title: c.subject))
        }
        return result.sorted { (a: PlanningBusy, b: PlanningBusy) -> Bool in
            if a.start != b.start { return a.start < b.start }
            return a.end < b.end
        }
    }

    // MARK: Grille

    /// Morceaux de la semaine. Un créneau déjà fait n'est dessiné qu'une fois : la session remplace le prévu,
    /// et ce qui reste à venir garde sa couleur de prévu. Une session à confirmer reste en retrait.
    static func pieces(weekStart: Date, busy: [PlanningBusy], sessions: [SessionFact], conflictIDs: Set<UUID>,
                       now: Date, calendar: Calendar) -> [PlanningWeekPiece] {
        var result: [PlanningWeekPiece] = []
        let counted: [SessionFact] = sessions.filter { $0.activity == .work || $0.activity == .education || $0.activity == .shopping }
        for s in counted {
            result += split(start: s.start, end: s.end ?? now, labelEnd: s.end ?? now, activity: s.activity,
                            isPlanned: !s.isConfirmed, isConflict: false, weekStart: weekStart, calendar: calendar)
        }
        for b in busy {
            let hit: Bool = b.shiftID.map { conflictIDs.contains($0) } ?? false
            let isDone: Bool = counted.contains(where: { (s: SessionFact) -> Bool in
                s.activity == b.activity && s.start < b.end && (s.end ?? now) > b.start
            })
            let from: Date = isDone ? max(b.start, now) : b.start
            let isMissed: Bool = !isDone && b.activity == .work && b.end <= now
            result += split(start: from, end: b.end, labelEnd: b.end, activity: b.activity,
                            isPlanned: true, isConflict: hit, weekStart: weekStart, calendar: calendar).map { (piece: PlanningWeekPiece) -> PlanningWeekPiece in
                var copy: PlanningWeekPiece = piece
                copy.isMissed = isMissed
                return copy
            }
        }
        return result
    }

    private static func split(start: Date, end: Date, labelEnd: Date, activity: ActivityType, isPlanned: Bool, isConflict: Bool,
                              weekStart: Date, calendar: Calendar) -> [PlanningWeekPiece] {
        if end <= start { return [] }
        var result: [PlanningWeekPiece] = []
        for (index, day) in PlanningRules.days(ofWeekStarting: weekStart, calendar: calendar).enumerated() {
            let next: Date = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
            let from: Date = max(start, day)
            let to: Date = min(end, next)
            if to <= from { continue }
            let last: Double = to == next ? 24 : hour(of: to, calendar: calendar)
            let first: Double = hour(of: from, calendar: calendar)
            if last <= first { continue }
            result.append(PlanningWeekPiece(day: index, startHour: first, endHour: last, start: start, end: labelEnd,
                                            activity: activity, isPlanned: isPlanned, isConflict: isConflict))
        }
        return result
    }

    /// Heure affichée, en décimal : 14:30 donne 14,5.
    static func hour(of date: Date, calendar: Calendar) -> Double {
        let c: DateComponents = calendar.dateComponents([.hour, .minute], from: date)
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
    }

    // MARK: Conflits

    /// Taf contre cours (`ClassWorkRules`), puis taf contre taf (`PlanningRules.overlapping`). Triés par début.
    /// Entre deux tafs, c'est le second qui porte le conflit. `ignored` : conflits de cours déjà réglés par l'utilisateur.
    static func clashes(shifts: [ShiftFact], classes: [ClassSlot], leaves: [LeaveFact], ignored: Set<String> = [],
                        now: Date, calendar: Calendar) -> [PlanningClash] {
        let work: [ShiftFact] = shifts
            .filter { $0.activity == .work && $0.end > now && !isOnLeave($0, leaves: leaves, calendar: calendar) }
            .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        let classClashes: [ClassWorkConflict] = ClassWorkRules.conflicts(shifts: work, classes: classes, now: now)
            .filter { !ignored.contains($0.id) }

        var result: [PlanningClash] = []
        for (index, shift) in work.enumerated() {
            var others: [PlanningBusy] = []
            if let found = classClashes.first(where: { $0.shift.id == shift.id }) {
                for c in found.classes {
                    others.append(PlanningBusy(start: c.start, end: c.end, activity: .education, placeID: c.placeUID, title: c.subject))
                }
            }
            let before: [PlanSlot] = work[..<index].map { PlanSlot(id: $0.id, start: $0.start, end: $0.end, activity: $0.activity) }
            for slot in PlanningRules.overlapping(start: shift.start, end: shift.end, in: before, excluding: shift.id) {
                let place: UUID? = work.first(where: { $0.id == slot.id })?.placeID
                others.append(PlanningBusy(shiftID: slot.id, start: slot.start, end: slot.end, activity: .work, placeID: place,
                                           title: ActivityType.work.title))
            }
            if others.isEmpty { continue }
            others.sort { ($0.start, $0.end) < ($1.start, $1.end) }
            result.append(PlanningClash(shift: shift, others: others, minutes: doubled(shift, others)))
        }
        return result
    }

    /// Minutes du créneau recouvertes par le reste, sans compter deux fois le même moment.
    private static func doubled(_ shift: ShiftFact, _ others: [PlanningBusy]) -> Int {
        let parts: [StudyBusy] = others.map { (o: PlanningBusy) -> StudyBusy in
            StudyBusy(start: max(o.start, shift.start), end: min(o.end, shift.end))
        }
        return StudySlotsRules.merged(parts).reduce(0) { (sum: Int, b: StudyBusy) -> Int in
            sum + Int(b.end.timeIntervalSince(b.start)) / 60
        }
    }

    // MARK: Horaires proposés

    /// Décaler ou avancer le créneau : même durée, même jour, trajet connu laissé avec les voisins (correction 6).
    /// `busy` : tout le prévu, le créneau lui-même est ignoré. `travel` : minutes mesurées d'un lieu à l'autre, nil si inconnues.
    static func moves(for shift: ShiftFact, busy: [PlanningBusy], travel: (UUID?, UUID?) -> Int?,
                      now: Date, calendar: Calendar) -> [PlanningMove] {
        let day: Date = calendar.startOfDay(for: shift.start)
        let next: Date = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        let around: [PlanningBusy] = busy.filter { $0.shiftID != shift.id && $0.start < next && $0.end > day }
        let length: TimeInterval = shift.end.timeIntervalSince(shift.start)
        var result: [PlanningMove] = []
        if let m = laterMove(shift, length: length, around: around, travel: travel), m.start > now, m.end <= next { result.append(m) }
        let opening: Date = calendar.date(bySettingHour: earliestHour, minute: 0, second: 0, of: day) ?? day
        if let m = earlierMove(shift, length: length, around: around, travel: travel), m.start > now, m.start >= opening { result.append(m) }
        return result
    }

    private static func laterMove(_ shift: ShiftFact, length: TimeInterval, around: [PlanningBusy],
                                  travel: (UUID?, UUID?) -> Int?) -> PlanningMove? {
        var start: Date = shift.start
        var binding: Int? = nil
        var isBound: Bool = false
        // Chaque tour passe derrière un voisin de plus : au plus un tour par voisin.
        for _ in 0...around.count {
            guard let hit = blocker(start: start, length: length, placeID: shift.placeID, around: around, travel: travel) else { break }
            binding = travel(hit.placeID, shift.placeID)
            isBound = true
            start = roundedUp(hit.end.addingTimeInterval(Double(binding ?? 0) * 60))
        }
        if !isBound || blocker(start: start, length: length, placeID: shift.placeID, around: around, travel: travel) != nil { return nil }
        return PlanningMove(direction: .later, start: start, end: start.addingTimeInterval(length),
                            travelMinutes: binding ?? 0, isTravelKnown: binding != nil)
    }

    private static func earlierMove(_ shift: ShiftFact, length: TimeInterval, around: [PlanningBusy],
                                    travel: (UUID?, UUID?) -> Int?) -> PlanningMove? {
        var start: Date = shift.start
        var binding: Int? = nil
        var isBound: Bool = false
        for _ in 0...around.count {
            guard let hit = blocker(start: start, length: length, placeID: shift.placeID, around: around, travel: travel) else { break }
            binding = travel(shift.placeID, hit.placeID)
            isBound = true
            start = roundedDown(hit.start.addingTimeInterval(-Double(binding ?? 0) * 60 - length))
        }
        if !isBound || blocker(start: start, length: length, placeID: shift.placeID, around: around, travel: travel) != nil { return nil }
        return PlanningMove(direction: .earlier, start: start, end: start.addingTimeInterval(length),
                            travelMinutes: binding ?? 0, isTravelKnown: binding != nil)
    }

    /// Premier voisin trop proche du créneau, trajets compris.
    private static func blocker(start: Date, length: TimeInterval, placeID: UUID?, around: [PlanningBusy],
                                travel: (UUID?, UUID?) -> Int?) -> PlanningBusy? {
        let end: Date = start.addingTimeInterval(length)
        return around.first(where: { (b: PlanningBusy) -> Bool in
            let arrival: Date = b.end.addingTimeInterval(Double(travel(b.placeID, placeID) ?? 0) * 60)
            let departure: Date = b.start.addingTimeInterval(-Double(travel(placeID, b.placeID) ?? 0) * 60)
            return start < arrival && end > departure
        })
    }

    private static func roundedUp(_ date: Date) -> Date {
        return Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / stepSeconds).rounded(.up) * stepSeconds)
    }

    private static func roundedDown(_ date: Date) -> Date {
        return Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / stepSeconds).rounded(.down) * stepSeconds)
    }

    /// Trajet mesuré entre deux lieux (médiane), 0 au même endroit, nil si l'app ne l'a jamais vu.
    static func knownTravel(from: UUID?, to: UUID?, routes: [QuoRoute]) -> Int? {
        guard let from = from, let to = to else { return nil }
        if from == to { return 0 }
        return routes.first(where: { $0.fromID == from && $0.toID == to })?.median
    }

    // MARK: Totaux

    /// Encore à faire pour une activité, hors congé : la fin du créneau en cours compte, comme dans Stats et Mon contrat.
    static func upcomingMinutes(_ activity: ActivityType, busy: [PlanningBusy], week: DateInterval, now: Date) -> Int {
        return busy
            .filter { $0.activity == activity && $0.end > max(now, week.start) && $0.start < week.end }
            .reduce(0) { (sum: Int, b: PlanningBusy) -> Int in
                // Une nuit du dimanche au lundi se partage entre les deux semaines, comme les heures faites.
                sum + max(0, Int(min(b.end, week.end).timeIntervalSince(max(b.start, now, week.start)))) / 60
            }
    }

    /// Tout ce qui était prévu dans la semaine pour une activité, passé compris, hors congé.
    static func plannedMinutes(_ activity: ActivityType, busy: [PlanningBusy], week: DateInterval) -> Int {
        return busy
            .filter { $0.activity == activity && $0.start >= week.start && $0.start < week.end }
            .reduce(0) { (sum: Int, b: PlanningBusy) -> Int in sum + Int(b.end.timeIntervalSince(b.start)) / 60 }
    }
}

extension AppFacts {
    /// Le planning sans les créneaux de taf posés un jour de congé : personne ne t'y attend.
    func withoutLeaveShifts(calendar: Calendar) -> AppFacts {
        if leaves.isEmpty { return self }
        var result: AppFacts = self
        result.shifts = shifts.filter { !PlanningWeekRules.isOnLeave($0, leaves: leaves, calendar: calendar) }
        return result
    }

    /// Un congé couvre ce jour.
    func isDayOff(_ day: Date, calendar: Calendar) -> Bool {
        return leaves.contains { PlanningRules.leaveCovers(day: day, startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }
    }
}
