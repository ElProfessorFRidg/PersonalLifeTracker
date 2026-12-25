import Foundation

/// Un créneau à créer en copiant un autre.
struct PlanningCopyItem: Equatable {
    let sourceID: UUID
    let start: Date
    let end: Date
}

/// Copie d'une semaine : ce qui s'ajoute, et ce qui est laissé parce que la même activité y est déjà.
struct PlanningCopyPlan: Equatable {
    var items: [PlanningCopyItem] = []
    var skipped: Int = 0
}

/// Le créneau prévu d'une session, et l'écart entre les deux.
struct PlannedMatch: Equatable {
    let shiftID: UUID?
    let start: Date
    let end: Date
    /// Fait moins prévu.
    let differenceMinutes: Int
}

/// Saisie et copie des créneaux, prévu contre réel créneau par créneau. Foundation seulement.
enum PlanningEditRules {
    /// Sans aucun créneau connu : 9 h à 13 h.
    static let defaultStartHour: Int = 9
    static let defaultMinutes: Int = 240

    // MARK: Déplacer un jour

    /// Le taf à venir de `day` posé sur `target`, aux mêmes heures. Nil si rien ne bouge, si le jour visé est passé ou si ça se marche dessus.
    static func moved(_ slots: [PlanSlot], from day: Date, to target: Date, now: Date, calendar: Calendar) -> [PlanSlot]? {
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: target)).day ?? 0
        if days == 0 { return nil }
        let chosen: [PlanSlot] = slots.filter { $0.activity == .work && $0.start > now && calendar.isDate($0.start, inSameDayAs: day) }
        let ids: Set<UUID> = Set(chosen.map { $0.id })
        let others: [PlanSlot] = slots.filter { $0.activity == .work && !ids.contains($0.id) }
        var result: [PlanSlot] = []
        for slot in chosen {
            guard let start = calendar.date(byAdding: .day, value: days, to: slot.start), let end = calendar.date(byAdding: .day, value: days, to: slot.end),
                  start > now, end > start, PlanningRules.overlapping(start: start, end: end, in: others, excluding: nil).isEmpty else { return nil }
            result.append(PlanSlot(id: slot.id, start: start, end: end, activity: slot.activity))
        }
        return result.isEmpty ? nil : result
    }

    // MARK: Heures

    /// Fin à l'heure choisie : le jour du début, ou le lendemain si cette heure est déjà passée au début.
    static func end(start: Date, time: Date, calendar: Calendar) -> Date {
        let same: Date = at(time, on: start, calendar: calendar)
        if same > start { return same }
        let next: Date = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: start)) ?? start.addingTimeInterval(86_400)
        return at(time, on: next, calendar: calendar)
    }

    /// Même jour que `day`, heure affichée de `time`.
    static func at(_ time: Date, on day: Date, calendar: Calendar) -> Date {
        let c: DateComponents = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: calendar.startOfDay(for: day)) ?? day
    }

    /// Horaires proposés pour un nouveau créneau : ceux du dernier taf du même jour de semaine, sinon du dernier taf connu, sinon 9 h à 13 h.
    /// Si le jour est déjà pris à ces heures-là, la proposition commence à la fin du dernier créneau du jour.
    static func suggestedHours(day: Date, slots: [PlanSlot], calendar: Calendar) -> DateInterval {
        let dayStart: Date = calendar.startOfDay(for: day)
        let next: Date = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let weekday: Int = calendar.component(.weekday, from: dayStart)
        let work: [PlanSlot] = slots
            .filter { (s: PlanSlot) -> Bool in s.activity == .work && s.end > s.start && !calendar.isDate(s.start, inSameDayAs: dayStart) }
            .sorted { $0.start < $1.start }
        let model: PlanSlot? = work.last(where: { calendar.component(.weekday, from: $0.start) == weekday }) ?? work.last
        let fallback: Date = calendar.date(bySettingHour: defaultStartHour, minute: 0, second: 0, of: dayStart) ?? dayStart
        let start: Date = model.map { at($0.start, on: dayStart, calendar: calendar) } ?? fallback
        let length: TimeInterval = model.map { $0.end.timeIntervalSince($0.start) } ?? Double(defaultMinutes) * 60
        let wanted: DateInterval = DateInterval(start: start, end: start.addingTimeInterval(length))

        let taken: [PlanSlot] = slots.filter { $0.start < next && $0.end > dayStart }
        if PlanningRules.overlapping(start: wanted.start, end: wanted.end, in: taken, excluding: nil).isEmpty { return wanted }
        // La fin du dernier créneau, tant qu'elle tombe ce jour-là.
        let last: Date = taken.map { $0.end }.max() ?? wanted.start
        if last < next { return DateInterval(start: last, end: last.addingTimeInterval(length)) }
        let first: Date = taken.map { $0.start }.min() ?? wanted.start
        let early: Date = first.addingTimeInterval(-length)
        return early >= dayStart ? DateInterval(start: early, end: first) : wanted
    }

    // MARK: Copie de semaine

    /// Copie vers une ou plusieurs semaines. Un créneau déjà là (même activité, heures qui se croisent) n'est pas doublé.
    static func copyPlan(slots: [PlanSlot], from source: Date, to targets: [Date], calendar: Calendar) -> PlanningCopyPlan {
        var plan: PlanningCopyPlan = PlanningCopyPlan()
        var known: [PlanSlot] = slots
        let sources: [PlanSlot] = PlanningRules.slots(inWeekStarting: source, slots: slots, calendar: calendar)
        for target in targets where target != source {
            for s in sources {
                guard let copy = PlanningRules.copyWeek(slots: [s], fromWeekStart: source, toWeekStart: target, calendar: calendar).first else { continue }
                let hits: [PlanSlot] = PlanningRules.overlapping(start: copy.start, end: copy.end, in: known, excluding: nil)
                if hits.contains(where: { $0.activity == s.activity }) {
                    plan.skipped += 1
                    continue
                }
                known.append(copy)
                plan.items.append(PlanningCopyItem(sourceID: s.id, start: copy.start, end: copy.end))
            }
        }
        return plan
    }

    /// Lundi de la dernière semaine remplie avant `week`, nil s'il n'y en a pas.
    static func lastFilledWeek(before week: Date, slots: [PlanSlot], calendar: Calendar) -> Date? {
        guard let last = slots.filter({ $0.start < week }).max(by: { $0.start < $1.start }) else { return nil }
        return PlanningRules.weekStart(for: last.start, calendar: calendar)
    }

    // MARK: Prévu contre réel

    /// Prévu jusqu'à maintenant dans la semaine : un créneau en cours compte sa part écoulée.
    static func elapsedMinutes(_ activity: ActivityType, busy: [PlanningBusy], week: DateInterval, now: Date) -> Int {
        return busy
            .filter { $0.activity == activity && $0.start >= week.start && $0.start < week.end }
            .reduce(0) { (sum: Int, b: PlanningBusy) -> Int in
                sum + PlanningRules.clippedMinutes(start: b.start, end: b.end, from: b.start, to: min(b.end, now))
            }
    }

    /// Le créneau prévu de cette session. Nil si elle en couvre plusieurs, ou si plusieurs sessions se partagent le même :
    /// l'écart se lit alors sur la journée.
    static func match(session: SessionFact, minutes: Int, sessions: [SessionFact], busy: [PlanningBusy]) -> PlannedMatch? {
        guard let end = session.end else { return nil }
        let planned: [PlanningBusy] = busy.filter { $0.activity == session.activity && ShiftChain.meets(session.start, end, $0.start, $0.end) }
        guard planned.count == 1, let slot = planned.first else { return nil }
        let shared: Bool = sessions.contains(where: { (s: SessionFact) -> Bool in
            s.id != session.id && s.activity == slot.activity && ShiftChain.meets(s.start, s.end ?? Date.distantFuture, slot.start, slot.end)
        })
        if shared { return nil }
        let length: Int = Int(slot.end.timeIntervalSince(slot.start)) / 60
        return PlannedMatch(shiftID: slot.shiftID, start: slot.start, end: slot.end, differenceMinutes: minutes - length)
    }

    /// Passé sans aucune session de la même activité.
    static func isMissed(_ slot: PlanningBusy, sessions: [SessionFact], now: Date) -> Bool {
        if slot.end > now { return false }
        return !sessions.contains(where: { (s: SessionFact) -> Bool in
            s.activity == slot.activity && ShiftChain.meets(s.start, s.end ?? now, slot.start, slot.end)
        })
    }
}
