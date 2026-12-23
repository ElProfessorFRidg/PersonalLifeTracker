import Foundation

// Accueil : ce que montrent le cadran, la question du haut et la carte « Cette semaine ». Pur : tout entre en paramètre.

/// Un moment prévu : créneau du planning ou cours de l'emploi du temps.
struct AccueilSlot: Equatable {
    let start: Date
    let end: Date
    let activity: ActivityType
    var placeID: UUID? = nil
    /// Matière du cours, vide sinon.
    var label: String = ""
    /// Créneau du planning, nil pour un cours de l'emploi du temps.
    var shiftID: UUID? = nil
}

/// Ce qui se lit au centre du cadran quand rien ne tourne.
enum AccueilIdle: Equatable {
    /// Prévu, commencé, mais pas démarré. `from` : l'heure de début sans recouvrir une session déjà notée.
    case missed(AccueilSlot, from: Date)
    case next(AccueilSlot)
    case total(ActivityType, seconds: Int)
    case nothing
}

/// Heures de la semaine face au contrat.
struct AccueilWeek: Equatable {
    let doneMinutes: Int
    /// Reste prévu au planning, en plus du fait.
    let plannedMinutes: Int
    /// Nil sans contrat en cours.
    let quotaMinutes: Int?

    /// Ce que le total prévu ajoute au contrat, 0 s'il tient dedans.
    var overMinutes: Int {
        guard let quota = quotaMinutes else { return 0 }
        return max(0, doneMinutes + plannedMinutes - quota)
    }

    /// « dépasse de » ou « reste », jamais les deux. Nil sans contrat, ou pile dans le contrat.
    var gapText: String? {
        guard let quota = quotaMinutes else { return nil }
        if overMinutes > 0 { return "dépasse de \(ContractHoursText.hours(overMinutes))" }
        return quota > doneMinutes ? "reste \(ContractHoursText.hours(quota - doneMinutes))" : nil
    }
}

enum AccueilRules {
    /// Après un arrêt, le total du jour reste affiché ce temps-là avant le prochain créneau.
    static let justStopped: TimeInterval = 1800

    // MARK: Créneaux

    /// Créneaux du planning et cours, du plus ancien au plus récent. Les cours arrivent déjà fusionnés avec le planning.
    static func slots(shifts: [ShiftFact], classes: [ClassSlot]) -> [AccueilSlot] {
        var result: [AccueilSlot] = []
        for s in shifts where s.activity != .education && s.end > s.start {
            result.append(AccueilSlot(start: s.start, end: s.end, activity: s.activity, placeID: s.placeID, shiftID: s.id))
        }
        for c in classes where c.end > c.start {
            let shift: ShiftFact? = shifts.first(where: { $0.activity == .education && $0.start == c.start && $0.end == c.end })
            result.append(AccueilSlot(start: c.start, end: c.end, activity: .education, placeID: c.placeUID,
                                      label: c.subject == "Cours" ? "" : c.subject, shiftID: shift?.id))
        }
        return result.sorted { (a: AccueilSlot, b: AccueilSlot) -> Bool in return a.start < b.start }
    }

    /// La prochaine journée de cours si elle commence dans les trois jours : ses heures, et le nom de son premier cours.
    static func nextSchoolDay(planned: [ShiftFact], slots: [AccueilSlot], now: Date) -> AccueilSlot? {
        let limit: Date = now.addingTimeInterval(72 * 3600)
        let next: ShiftFact? = planned.first { (s: ShiftFact) -> Bool in
            return s.activity == .education && s.note != EcoleClasses.revisionNote && s.start > now && s.start < limit
        }
        guard let day = next else { return nil }
        let first: AccueilSlot? = slots.first(where: { $0.activity == .education && $0.start == day.start })
        return AccueilSlot(start: day.start, end: day.end, activity: .education, placeID: day.placeID, label: first?.label ?? "")
    }

    /// Vrai si une session de la même activité touche ce créneau : il a eu lieu, même en partie.
    static func isCovered(_ slot: AccueilSlot, sessions: [SessionFact], now: Date) -> Bool {
        return sessions.contains { (s: SessionFact) -> Bool in
            return s.activity == slot.activity && s.start < slot.end && (s.end ?? now) > slot.start
        }
    }

    // MARK: Centre du cadran

    static func idle(slots: [AccueilSlot], sessions: [SessionFact], workSeconds: Int, studySeconds: Int,
                     now: Date, calendar: Calendar) -> AccueilIdle {
        let lastEnd: Date? = sessions.compactMap { $0.end }.filter { $0 <= now }.max()
        if let slot = slots.first(where: { $0.start <= now && $0.end > now && !isCovered($0, sessions: sessions, now: now) }) {
            return .missed(slot, from: max(slot.start, lastEnd ?? slot.start))
        }
        var total: AccueilIdle? = nil
        if workSeconds >= 60 {
            total = .total(.work, seconds: workSeconds)
        } else if studySeconds >= 60 {
            total = .total(.education, seconds: studySeconds)
        }
        let next: AccueilSlot? = slots.first(where: { $0.start > now })
        let isFresh: Bool = lastEnd.map { now.timeIntervalSince($0) < justStopped } ?? false
        if let known = total {
            guard let slot = next, calendar.isDate(slot.start, inSameDayAs: now), !isFresh else { return known }
            return .next(slot)
        }
        return next.map { AccueilIdle.next($0) } ?? .nothing
    }

    // MARK: Cadran

    /// Sessions du jour en plein, puis ce qui reste prévu en retrait. Une session de nuit est coupée à minuit.
    static func dial(sessions: [SessionFact], slots: [AccueilSlot], now: Date, calendar: Calendar) -> [DialSegment] {
        let day: DateInterval = FactPeriods.day(now, calendar: calendar)
        var result: [DialSegment] = []
        for s in sessions where s.start < day.end && (s.end ?? now) > day.start {
            result.append(segment(from: s.start, to: s.end ?? now, tone: s.activity.tone, isPlanned: false, now: now, calendar: calendar))
        }
        for slot in slots {
            guard let part = remaining(slot, sessions: sessions, now: now), part.start < day.end else { continue }
            result.append(segment(from: part.start, to: part.end, tone: slot.activity.tone, isPlanned: true, now: now, calendar: calendar))
        }
        return result
    }

    private static func segment(from: Date, to: Date, tone: PLTTone, isPlanned: Bool, now: Date, calendar: Calendar) -> DialSegment {
        return DialSegment(startHour: DialMath.hour(of: from, day: now, calendar: calendar),
                           endHour: DialMath.hour(of: to, day: now, calendar: calendar), tone: tone, isPlanned: isPlanned)
    }

    /// Ce qui reste à faire d'un créneau : tout s'il n'a pas commencé, la suite s'il est entamé, rien s'il est passé.
    private static func remaining(_ slot: AccueilSlot, sessions: [SessionFact], now: Date) -> DateInterval? {
        if slot.end <= now { return nil }
        let from: Date = isCovered(slot, sessions: sessions, now: now) ? max(slot.start, now) : slot.start
        return DateInterval(start: from, end: slot.end)
    }

    /// Lu par VoiceOver à la place du cadran.
    static func dialSummary(sessions: [SessionFact], slots: [AccueilSlot], now: Date, calendar: Calendar) -> String {
        let day: DateInterval = FactPeriods.day(now, calendar: calendar)
        var parts: [String] = []
        for s in sessions where s.start < day.end && (s.end ?? now) > day.start {
            let from: String = Formatting.clock(max(s.start, day.start), calendar: calendar)
            let to: String = s.end.map { Formatting.clock($0, calendar: calendar) } ?? "maintenant"
            parts.append("\(s.activity.title) de \(from) à \(to).")
        }
        for slot in slots where slot.end > now && slot.start < day.end {
            parts.append("\(slot.activity.title) prévu de \(range(slot, calendar: calendar)).")
        }
        return parts.isEmpty ? "Rien aujourd'hui." : parts.joined(separator: " ")
    }

    // MARK: Question du haut

    /// La session sur laquelle poser une question : d'abord celle en cours, puis la plus récente pas reportée.
    static func question(candidates: [NowCandidate], postponed: Set<UUID>) -> UUID? {
        switch DaySummary.decideNow(candidates: candidates, postponed: postponed) {
        case .confirmDetected(let id), .chooseDoubt(let id):
            return id
        case .confirmRunning:
            return DaySummary.waiting(candidates: candidates).first(where: { !postponed.contains($0.id) && $0.end != nil })?.id
        case .firstDay, .calm:
            return nil
        }
    }

    // MARK: Semaine

    /// Même calcul que l'écran Heures du contrat. Sans contrat : le total confirmé de la semaine, comme les Stats.
    static func week(facts: AppFacts, confirmed: [DaySessionInput], now: Date, calendar: Calendar) -> AccueilWeek {
        if let contract = facts.contract(on: now, calendar: calendar), contract.weeklyHours > 0 {
            let period: DateInterval = FactPeriods.week(now, calendar: calendar)
            let sessions: [HoursSessionInput] = facts.sessions
                .filter { $0.activity == .work && $0.overlaps(period, now: now) }
                .map { (s: SessionFact) -> HoursSessionInput in
                    let kept = SessionDurations.worked(base: facts.base, start: s.start, end: s.end, chosenStart: s.chosenStart,
                                                       chosenEnd: s.chosenEnd, unpaid: s.unpaid, now: now, calendar: calendar)
                    return HoursSessionInput(start: s.start, end: s.end, minutes: kept.isProvisional ? nil : kept.seconds / 60,
                                             isConfirmed: s.isConfirmed)
                }
            let planned: [HoursPlannedShift] = facts.shifts
                .filter { $0.activity == .work && ($0.employerID == nil || $0.employerID == contract.employerID) && $0.end > period.start }
                .map { HoursPlannedShift(start: $0.start, end: $0.end) }
            let input: HoursContractInput = HoursContractInput(weeklyMinutes: Int((contract.weeklyHours * 60).rounded()),
                                                               start: contract.start, end: contract.end)
            let report: ContractHoursReport = ContractHoursBalance.report(contract: input, sessions: sessions, planned: planned,
                                                                         today: now, rule: .unknown, calendar: calendar)
            if let week = report.current {
                return AccueilWeek(doneMinutes: week.doneMinutes, plannedMinutes: week.plannedRemainingMinutes, quotaMinutes: week.quotaMinutes)
            }
        }
        let total: StatsResult = StatsAggregator.aggregate(period: .week, reference: now, inputs: confirmed, base: facts.base,
                                                           now: now, calendar: calendar)
        return AccueilWeek(doneMinutes: total.workSeconds / 60, plannedMinutes: 0, quotaMinutes: nil)
    }

    // MARK: Textes

    /// « 18:00 à 21:00 »
    static func range(_ slot: AccueilSlot, calendar: Calendar) -> String {
        return "\(Formatting.clock(slot.start, calendar: calendar)) à \(Formatting.clock(slot.end, calendar: calendar))"
    }

    /// « Aujourd'hui », « Demain », « Hier », sinon « Ven. 25 déc. ».
    static func dayName(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if days == 0 { return "Aujourd'hui" }
        if days == 1 { return "Demain" }
        if days == -1 { return "Hier" }
        let text: String = Formatting.formatter("EEE d MMM", calendar: calendar).string(from: date)
        return String(text.prefix(1)).uppercased() + String(text.dropFirst())
    }

    /// « Mercredi 23 », « Vendredi 1er ».
    static func title(_ date: Date, calendar: Calendar) -> String {
        let isFirst: Bool = calendar.component(.day, from: date) == 1
        let text: String = Formatting.formatter(isFirst ? "EEEE d'er'" : "EEEE d", calendar: calendar).string(from: date)
        return String(text.prefix(1)).uppercased() + String(text.dropFirst())
    }
}
