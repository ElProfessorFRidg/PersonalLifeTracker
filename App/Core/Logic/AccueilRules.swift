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
    /// Un cours en ce moment, chez quelqu'un qui ne compte pas ses cours : rien à démarrer.
    case inClass(AccueilSlot)
    case next(AccueilSlot)
    case total(ActivityType, seconds: Int)
    case nothing
}

/// Heures de la semaine face au contrat.
struct AccueilWeek: Equatable {
    let doneMinutes: Int
    /// Reste prévu au planning, en plus du fait.
    let plannedMinutes: Int
    /// Nil sans contrat en cours, ou en congé toute la semaine.
    let quotaMinutes: Int?
    /// Congé, ou contrat qui finit cette semaine : ce qui manque ne « reste » pas à faire.
    var isLackExcused: Bool = false
    /// Taf passé sans réponse, jamais compté comme fait.
    var waitingMinutes: Int = 0

    /// En plus ou en moins que le contrat, comme dans Planning, Stats et Mon contrat.
    var gap: HoursGap? {
        return HoursGap.of(done: doneMinutes, waiting: waitingMinutes, planned: plannedMinutes, contract: quotaMinutes, isFinished: false,
                           isLackExcused: isLackExcused)
    }
}

extension AccueilSlot {
    /// Tu as déjà dit que t'y étais pas.
    func isRefused(_ refused: Set<String>) -> Bool {
        return shiftID.map { refused.contains(PlannedWorkDismissals.id(shift: $0, start: start, end: end)) } ?? false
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
                                      label: c.subject == "Cours" ? "" : c.title, shiftID: shift?.id))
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

    /// Un lieu de cours, ou des cours notés depuis un mois. Sinon, demander « T'y es ? » à chaque cours ne sert à rien.
    static func tracksClasses(_ facts: AppFacts, now: Date) -> Bool {
        return facts.places.contains { $0.type == .cours } || facts.sessions.contains { $0.activity == .education && now.timeIntervalSince($0.start) < 30 * 86_400 }
    }

    /// Il y avait cours aujourd'hui, et le dernier est passé.
    static func isAfterClasses(_ slots: [AccueilSlot], now: Date, calendar: Calendar) -> Bool {
        let lessons: [AccueilSlot] = slots.filter { $0.activity == .education && calendar.isDate($0.start, inSameDayAs: now) }
        return !lessons.isEmpty && lessons.allSatisfy { $0.end <= now }
    }

    static func idle(slots: [AccueilSlot], sessions: [SessionFact], workSeconds: Int, studySeconds: Int, tracksClasses: Bool = true,
                     now: Date, calendar: Calendar) -> AccueilIdle {
        let lastEnd: Date? = sessions.compactMap { $0.end }.filter { $0 <= now }.max()
        let open: [AccueilSlot] = slots.filter { $0.start <= now && $0.end > now && !isCovered($0, sessions: sessions, now: now) }
        // Du taf au même moment : c'est lui qui se démarre.
        if let slot = open.first(where: { $0.activity != .education || tracksClasses }) {
            return .missed(slot, from: max(slot.start, lastEnd ?? slot.start))
        }
        if let slot = open.first { return .inClass(slot) }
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

    /// Au centre du cadran. Un autre jour que demain : c'est le jour qu'on lit en grand, sinon l'heure passe pour celle d'aujourd'hui.
    static func centerText(_ slot: AccueilSlot, name: String, now: Date, calendar: Calendar) -> (title: String, figure: String, caption: String) {
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: slot.start)).day ?? 0
        if days <= 1 {
            return (title: "\(slot.activity.title) \(dayName(slot.start, now: now, calendar: calendar).lowercased())",
                    figure: Formatting.clock(slot.start, calendar: calendar),
                    caption: "\(name), jusqu'à \(Formatting.clock(slot.end, calendar: calendar))")
        }
        let next: String = slot.activity == .work ? "Prochain taf" : (slot.activity == .education ? "Prochains cours" : slot.activity.title)
        let day: String = Formatting.formatter("EEE d", calendar: calendar).string(from: slot.start)
        return (title: next, figure: String(day.prefix(1)).uppercased() + String(day.dropFirst()), caption: range(slot, calendar: calendar))
    }

    /// Rentré à 0 h 20 d'un service commencé la veille : jusqu'à 5 h, c'est ce service entier qui se lit, pas ses vingt dernières minutes.
    static func lateNight(_ facts: AppFacts, now: Date, calendar: Calendar) -> SessionFact? {
        guard calendar.component(.hour, from: now) < 5, let night = AskNight.current(facts, now: now, calendar: calendar), night.end != nil, night.isConfirmed else { return nil }
        return night
    }

    /// Tout ce qui était prévu aujourd'hui est fini, et t'as bossé : redémarrer n'est plus l'action du jour. Sans planning, on ne sait pas.
    static func isDayDone(_ facts: AppFacts, now: Date, calendar: Calendar) -> Bool {
        // Une nuit commencée hier et finie ce matin compte pour aujourd'hui.
        let midnight: Date = calendar.startOfDay(for: now)
        let planned: [ShiftFact] = facts.shifts.filter { $0.activity == .work && ($0.end > midnight && $0.start < now || calendar.isDate($0.start, inSameDayAs: now)) }
        guard !planned.isEmpty, planned.allSatisfy({ $0.end <= now }) else { return false }
        return facts.sessions.contains { (one: SessionFact) -> Bool in one.activity == .work && one.end.map { $0 <= now && $0 > midnight } == true }
    }

    /// « Démarrer le taf ». Le nom du lieu seulement quand il y en a plusieurs du même type.
    static func startTitle(_ activity: ActivityType, placeName: String?, isOnlyPlace: Bool) -> String {
        if let name = placeName, !isOnlyPlace { return "Démarrer, \(name)" }
        switch activity {
        case .work: return "Démarrer le taf"
        case .education: return "Démarrer les cours"
        default: return "Démarrer, \(activity.title)"
        }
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

    /// Ce qui se lit à `hour` sous le doigt : une session, un créneau prévu, ou le temps libre jusqu'au prochain.
    static func reading(hour: Double, sessions: [SessionFact], slots: [AccueilSlot], now: Date, calendar: Calendar,
                        name: (AccueilSlot) -> String) -> DialReading {
        let day: DateInterval = FactPeriods.day(now, calendar: calendar)
        let minutes: Int = Int((hour * 60).rounded())
        let date: Date = calendar.date(bySettingHour: minutes / 60 % 24, minute: minutes % 60, second: 0, of: day.start) ?? day.start
        let clock: String = Formatting.clock(date, calendar: calendar)
        // La dernière commencée gagne, comme au-dessus sur le dessin.
        if let s = sessions.last(where: { $0.start <= date && date < ($0.end ?? now) }) {
            let title: String = s.placeName.flatMap { $0.isEmpty ? nil : $0 } ?? s.activity.title
            let end: String = s.end.map { "\(Formatting.clock(s.start, calendar: calendar)) à \(Formatting.clock($0, calendar: calendar))" }
                ?? "depuis \(Formatting.clock(s.start, calendar: calendar))"
            return DialReading(clock: clock, title: title, caption: end, tone: s.activity.tone)
        }
        for slot in slots {
            guard let part = remaining(slot, sessions: sessions, now: now), part.start <= date, date < part.end else { continue }
            return DialReading(clock: clock, title: name(slot), caption: "prévu, \(range(slot, calendar: calendar))", tone: slot.activity.tone)
        }
        guard date >= now else { return DialReading(clock: clock, title: "Rien de noté") }
        let next: Date? = slots.map { $0.start }.filter { $0 > date && $0 < day.end }.min()
        return DialReading(clock: clock, title: "Libre", caption: next.map { "jusqu'à \(Formatting.clock($0, calendar: calendar))" } ?? "")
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
        if let contract = facts.weekContract(on: now, calendar: calendar), contract.weeklyHours > 0 {
            let period: DateInterval = FactPeriods.week(now, calendar: calendar)
            let sessions: [HoursSessionInput] = ContractHoursInputs.sessions(facts.sessions.filter { $0.overlaps(period, now: now) },
                                                                             base: facts.base, now: now, calendar: calendar)
            let parts = ContractHoursInputs.split(shifts: facts.shifts.filter { $0.end > period.start }, leaves: facts.leaves,
                                                  contract: contract, calendar: calendar)
            let report: ContractHoursReport = ContractHoursBalance.report(contract: ContractHoursInputs.contract(contract, among: facts.contracts, calendar: calendar), sessions: sessions,
                                                                         planned: parts.planned, leave: parts.leave, today: now, rule: .unknown,
                                                                         trackedSince: period.start, calendar: calendar)
            if let week = report.current {
                // Semaine entière de congé : rien n'est attendu.
                return AccueilWeek(doneMinutes: week.doneMinutes, plannedMinutes: week.plannedRemainingMinutes,
                                   quotaMinutes: week.quotaMinutes > 0 ? week.quotaMinutes : nil, isLackExcused: week.isLackExcused)
            }
        }
        let total: StatsResult = StatsAggregator.aggregate(period: .week, reference: now, inputs: confirmed, base: facts.base,
                                                           now: now, calendar: calendar)
        return AccueilWeek(doneMinutes: total.workSeconds / 60, plannedMinutes: 0, quotaMinutes: nil)
    }

    /// La semaine d'après, telle que prévue : même calcul que « Cette semaine », congés retirés. Nil si rien n'est prévu.
    static func nextWeek(facts: AppFacts, now: Date, calendar: Calendar) -> AccueilWeek? {
        let period: DateInterval = FactPeriods.week(now, calendar: calendar, offset: 1)
        var ahead: AppFacts = facts
        ahead.sessions = []
        let week: AccueilWeek = self.week(facts: ahead, confirmed: [], now: period.start, calendar: calendar)
        if week.quotaMinutes != nil { return week.plannedMinutes > 0 ? week : nil }
        let minutes: Int = facts.shifts.filter { (s: ShiftFact) -> Bool in
            return s.activity == .work && s.start >= period.start && s.start < period.end
                && !PlanningWeekRules.isOnLeave(s, leaves: facts.leaves, calendar: calendar)
        }.reduce(0) { $0 + $1.minutes }
        return minutes > 0 ? AccueilWeek(doneMinutes: 0, plannedMinutes: minutes, quotaMinutes: nil) : nil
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
        let text: String = DonneesText.ordinal(Formatting.formatter("EEE d MMM", calendar: calendar).string(from: date))
        return String(text.prefix(1)).uppercased() + String(text.dropFirst())
    }

    /// « Mercredi 23 », « Vendredi 1er ».
    static func title(_ date: Date, calendar: Calendar) -> String {
        let isFirst: Bool = calendar.component(.day, from: date) == 1
        let text: String = Formatting.formatter(isFirst ? "EEEE d'er'" : "EEEE d", calendar: calendar).string(from: date)
        return String(text.prefix(1)).uppercased() + String(text.dropFirst())
    }
}

/// Les heures du contrat atteintes : une petite fête, une fois par semaine. Pur.
enum WeekGoal {
    static let key: String = "plt.goal.week"

    /// La semaine à retenir quand il y a de quoi fêter, nil sinon.
    static func reached(_ week: AccueilWeek, now: Date, last: String, calendar: Calendar) -> String? {
        guard let quota = week.quotaMinutes, quota > 0, week.doneMinutes >= quota else { return nil }
        let c: DateComponents = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
        let id: String = "\(c.yearForWeekOfYear ?? 0)-\(c.weekOfYear ?? 0)"
        return id == last ? nil : id
    }
}
