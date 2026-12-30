import Foundation

/// Le fait en dessin, dans le coin de la carte.
enum SmartGlance: Equatable {
    /// Une part faite, de 0 à 1.
    case share(Double)
    /// Une page de calendrier.
    case day(Date)
    /// Une heure sur un cadran.
    case time(Date)
    /// Des jours ou des semaines, de 0 à 1.
    case bars([Double])

    static func bars(of values: [Int]) -> SmartGlance {
        let top: Double = Double(max(1, values.max() ?? 1))
        return .bars(values.map { Double(max(0, $0)) / top })
    }
}

/// Une fonction qui sert maintenant, et le fait de tes données qui le montre.
struct SmartPick: Identifiable, Equatable {
    /// Change quand la raison change (un mois, un créneau) : « Masquer » ne cache que celle-là.
    let id: String
    let moduleID: String
    let title: String
    let reason: String
    /// 100 : à traiter maintenant. 70 : utile aujourd'hui. 40 : bon à savoir. 20 : à découvrir.
    let score: Int
    var tone: PLTTone = .neutral
    /// Nil : l'icône de la fonction.
    var symbol: String? = nil
    var glance: SmartGlance? = nil

    func showing(_ glance: SmartGlance) -> SmartPick {
        var copy: SmartPick = self
        copy.glance = glance
        return copy
    }

    init(_ moduleID: String, key: String, title: String, reason: String, score: Int, tone: PLTTone = .neutral, symbol: String? = nil) {
        self.id = "\(moduleID)-\(key)"
        self.moduleID = moduleID
        self.title = title
        self.reason = reason
        self.score = score
        self.tone = tone
        self.symbol = symbol
    }

    init(_ nudge: ModuleNudge) {
        id = nudge.id
        moduleID = nudge.moduleID
        title = nudge.title
        reason = DonneesText.label(nudge.message)
        score = nudge.priority
        tone = nudge.tone
        symbol = nudge.symbol
    }

    /// Une fois ouverte, elle a servi. À traiter : elle reste tant que ce n'est pas fait.
    var isInformative: Bool { return score < 60 }
}

/// Où une proposition s'affiche. Chaque écran ne montre que ce qui le concerne.
enum SmartSpot: CaseIterable {
    case home
    case planning
    case stats
    case pay
    case contract
    case leave
    case study

    /// Nil : tout.
    var moduleIDs: Set<String>? {
        switch self {
        case .home: return nil
        case .planning:
            return ["planning_ocr", "availability_planner", "meet_up", "study_slots", "blocked_periods", "plan_proposals", "schedule_rotation", "premium_planner",
                    "short_night", "rest_alert", "load_forecast", "low_period_alert", "planning_diff", "class_work_tradeoff", "shift_swaps",
                    "delay_log", "departure_checklist", "weekend_preview", "holiday_outlook", "notice_check", "last_minute_offer", "work_messages"]
        case .stats:
            return ["trophees", "resolutions", "heatmap", "regularity", "self_compare", "weekly_balance", "day_replay", "true_hourly_rate", "pattern_detection", "month_forecast",
                    "data_trust", "send_hours_reminder"]
        case .pay:
            return ["payslip_check", "pay_date", "pay_period", "month_forecast", "premium_planner", "send_hours_reminder", "pay_reconciliation", "leaving_job",
                    "tax_threshold", "savings", "price_tag", "until_payday", "subscriptions", "extra_time", "expenses", "tips", "debts", "true_hourly_rate", "travel_cost"]
        case .contract:
            return ["contract_check", "extra_time", "notice_check", "leaving_job", "interview_prep", "job_hunt", "job_duel", "experience_log", "proof_pack", "rest_alert", "employment",
                    "internship_log", "contract_journal", "availability_planner", "work_messages", "contract_hours", "job_perks", "till_codes", "multi_employer"]
        case .leave: return ["vacation_prep", "vacation_mode", "return_recap", "holiday_outlook", "school_calendar"]
        case .study: return ["homework", "grades", "flashcards", "study_slots", "exam_mode", "bac_grade", "parcoursup", "exam_budget", "class_work_tradeoff", "school_timetable", "school_calendar"]
        }
    }
}

/// Ce que l'app sait de toi en plus des sessions et du planning.
struct SmartContext {
    var active: Set<String>
    /// Premier examen à venir.
    var exam: Date? = nil
    /// Terminale : l'examen choisi est un bac général ou techno.
    var habits: [ToolVisit] = []
    /// Emploi du temps encore vide.
    var needsCourses: Bool = false
    /// Le montant tel que l'app l'affiche, ou masqué.
    var hidden: Set<String> = []
    /// Vues plusieurs jours sans être touchées (`IgnoredPicks`).
    var ignored: Set<String> = []
    /// Fonctions dont tu as fermé la carte plusieurs fois.
    var refusedModules: Set<String> = []
    /// « J'y étais pas », par créneau (`PlannedWorkDismissals`).
    var refusedShifts: Set<String> = []
    /// Sessions dont le dépassement est déjà noté, ou « Rien à noter ».
    var notedOverruns: Set<UUID> = []
    /// Fiches de paie déjà recopiées, « employeur|AAAA-MM ».
    var filledSlips: Set<String> = []
    /// Le coucher de ce soir, lu le soir seulement.
    var night: NightPlan? = nil
    /// Les bonnes dates de congé, calculées par l'écran Congés.
    var leaveIdeas: [LeaveIdea] = []
    /// Un widget a déjà lu les données.
    var hasWidget: Bool = true
    /// Jour de clôture de la paie, 0 pour le mois entier.
    var closingDay: Int = 0
    /// « C'est pas mes horaires », dans Habitudes de planning. 0 : jamais dit.
    var refusedPattern: Int = 0
}

/// Choisit quoi proposer, quand et pourquoi. Pur : les mêmes données donnent toujours la même liste.
enum SmartPicks {
    static let limit: Int = 6

    /// Les messages des fonctions d'abord, puis ce que tes données suggèrent, une seule fois par fonction.
    static func list(spot: SmartSpot, facts: AppFacts, nudges: [ModuleNudge], context: SmartContext, now: Date, calendar: Calendar) -> [SmartPick] {
        let moment: SmartMoment = SmartMoment(facts: facts, context: context, now: now, calendar: calendar)
        var all: [SmartPick] = nudges.map { SmartPick($0) }
        all += moment.picks(exam: context.exam)
        if let night = context.night, let sleep = moment.bedtime(night) { all.append(sleep) }
        if let leave = moment.leave(context.leaveIdeas) { all.append(leave) }
        // Active, la fonction le demande elle-même.
        if !context.active.contains("tips"), let tips = moment.tips { all.append(tips) }
        if context.needsCourses, let classes = moment.classes { all.append(classes) }
        if spot == .home {
            if let first = moment.firstPlanning { all.append(first) }
            all += ToolHabits.usual(context.habits, active: context.active, now: now, calendar: calendar)
        }
        // En congé ou en arrêt, l'Accueil laisse les chiffres du taf dans les Bilans.
        let isOff: Bool = facts.running == nil && facts.isDayOff(calendar.startOfDay(for: now), calendar: calendar)
        if spot == .stats || (spot == .home && !isOff) {
            all += moment.discoveries(seen: Set(context.habits.map { $0.id }), hidden: context.hidden.union(spot == .home ? context.ignored : []), hasWidget: context.hasWidget)
        }
        let allowed: Set<String>? = spot.moduleIDs
        var said: Set<String> = []
        let kept: [SmartPick] = all.filter { (p: SmartPick) -> Bool in
            if context.hidden.contains(p.id) { return false }
            if spot == .home && (moment.canWait(p.moduleID) || context.refusedModules.contains(p.moduleID) || (p.isInformative && context.ignored.contains(p.id))) { return false }
            if let ids = allowed, !ids.contains(p.moduleID) { return false }
            // Une fonction coupée qui sonne ou change un calcul se propose ailleurs, avec son interrupteur.
            return context.active.contains(p.moduleID) || !ToolSpots.switched.contains(p.moduleID)
        }
        return kept.enumerated()
            .sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
            .map { $0.element }
            .filter { said.insert($0.moduleID).inserted }
    }
}

/// Le moment, lu une fois : ce qui tourne, ce qui vient de finir, ce qui arrive.
struct SmartMoment {
    let facts: AppFacts
    let now: Date
    let calendar: Calendar
    let closingDay: Int
    private let context: SmartContext

    private let hour: Int
    private let day: Int
    /// 1 lundi, 7 dimanche.
    private let weekday: Int
    private let monthDays: Int
    private let work: [ShiftFact]

    init(facts: AppFacts, context: SmartContext, now: Date, calendar: Calendar) {
        self.facts = facts
        self.context = context
        closingDay = context.closingDay
        self.now = now
        self.calendar = calendar
        hour = calendar.component(.hour, from: now)
        day = calendar.component(.day, from: now)
        weekday = (calendar.component(.weekday, from: now) + 5) % 7 + 1
        monthDays = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        work = facts.shifts.filter { $0.activity == .work && !PlanningWeekRules.isOnLeave($0, leaves: facts.leaves, calendar: calendar) }
    }

    func picks(exam: Date?) -> [SmartPick] {
        let found: [SmartPick?] = [late, unknownEnd, overrun, goingHome, fillNextWeek, scanNextWeek, askPlanning, dispos, tooManyHours, payslip, sendHours, monthEnd, contractEnd, leaving, jobHunt, holiday, revising, revision(exam),
                                   busyDay, replay, balance, freeSaturday, twoJobs, twoPlaces]
        return found.compactMap { $0 }
    }

    /// Vrai pendant des semaines : l'Accueil le dit quelques jours, l'écran concerné le garde tout le temps.
    func canWait(_ id: String) -> Bool {
        switch id {
        case "contract_journal": return weekday > 2
        case "month_forecast": return day < monthDays - 6
        case "payslip_check": return day > 10
        case "meet_up": return weekday < 4
        default: return false
        }
    }

    // MARK: Autour d'un créneau

    /// Le taf a commencé et rien ne tourne : tu es en route, ou la détection n'a rien vu.
    private var late: SmartPick? {
        guard facts.running == nil,
              let shift = work.first(where: { $0.start <= now.addingTimeInterval(-180) && $0.start > now.addingTimeInterval(-5400) && $0.end > now }),
              !context.refusedShifts.contains(PlannedWorkDismissals.id(shift: shift.id, start: shift.start, end: shift.end)),
              !facts.sessions.contains(where: { $0.end ?? now > shift.start }) else { return nil }
        return SmartPick("delay_log", key: key(shift.start), title: "En retard ?", reason: "Taf à \(clock(shift.start))", score: 95, tone: .work)
            .showing(.time(shift.start))
    }

    /// Au taf sans heure de fin connue : la dire lance le compte à rebours.
    private var unknownEnd: SmartPick? {
        guard let session = facts.running, session.activity == .work, now.timeIntervalSince(session.start) < 10 * 3600,
              QuoCountdownRules.expectedEnd(for: session, facts: facts, calendar: calendar, now: now) == nil else { return nil }
        return SmartPick("end_of_day_countdown", key: session.id.uuidString, title: "Tu finis quand ?", reason: "Au taf depuis \(clock(session.start))",
                         score: 73, tone: .work)
            .showing(.time(session.start))
    }

    static let bedFromHour: Int = 19

    /// Le soir, tant que l'heure n'est pas passée. Une nuit trop courte est déjà dite par son alerte.
    func bedtime(_ night: NightPlan) -> SmartPick? {
        guard hour >= SmartMoment.bedFromHour, night.bed > now, night.sleepMinutes >= ShortNightRules.wantedSleep, night.bed.timeIntervalSince(now) < 6 * 3600 else { return nil }
        return SmartPick("short_night", key: dayKey(night.wake), title: "Au lit à \(clock(night.bed))", reason: "8 h avant de te lever à \(clock(night.wake))",
                         score: 47, symbol: "moon.zzz.fill")
            .showing(.time(night.bed))
    }

    static let leaveWithinDays: Int = 35

    /// Une bonne date qu'il faut demander bientôt, seulement si le repos vaut au moins le double des jours posés.
    func leave(_ ideas: [LeaveIdea]) -> SmartPick? {
        let limit: Date = calendar.date(byAdding: .day, value: SmartMoment.leaveWithinDays, to: now) ?? now
        let good: [LeaveIdea] = ideas.filter { $0.start > now && $0.start <= limit && $0.cost > 0 && $0.restDays >= $0.cost * 2 }
        guard let best = good.max(by: { $0.restDays * $1.cost < $1.restDays * $0.cost }) else { return nil }
        return SmartPick("leave", key: dayKey(best.start), title: "Pose \(DonneesText.plural(best.cost, "jour", "jours")), \(best.restDays) de repos",
                         reason: "Dès le \(DonneesText.day(best.restStart, calendar: calendar))", score: 44, tone: .work)
            .showing(.day(best.restStart))
    }

    /// Une session finie depuis peu, bien après l'heure prévue.
    private var overrun: SmartPick? {
        guard let last = facts.sessions.last(where: { $0.activity == .work && $0.end != nil }), let end = last.end,
              now.timeIntervalSince(end) < 6 * 3600, now >= end, !context.notedOverruns.contains(last.id),
              let shift = work.last(where: { $0.start < end && $0.end > last.start }) else { return nil }
        let minutes: Int = Int(end.timeIntervalSince(shift.end)) / 60
        if minutes < 10 { return nil }
        return SmartPick("extra_time", key: last.id.uuidString, title: "\(minutes) min en plus", reason: "Fini à \(clock(end)), prévu \(clock(shift.end))",
                         score: 72, tone: .work)
            .showing(.time(end))
    }

    /// Un service vient de finir dans un resto, un bar, un café. « Masquer » le range pour ce lieu.
    var tips: SmartPick? {
        guard facts.running == nil, let last = facts.sessions.last(where: { $0.end != nil }), last.activity == .work, let end = last.end,
              now >= end, now.timeIntervalSince(end) < 3 * 3600, let place = facts.place(last.placeID), Tips.fits(place.name) else { return nil }
        return SmartPick("tips", key: place.id.uuidString, title: "T'as eu des pourboires ?", reason: place.name, score: 56, tone: .work)
            .showing(.time(end))
    }

    /// Tu viens de finir, et rien d'autre n'est prévu dans l'heure : le message est prêt.
    private var goingHome: SmartPick? {
        guard facts.running == nil, let last = facts.sessions.last(where: { $0.end != nil }), let end = last.end,
              last.activity == .work || last.activity == .education, facts.place(last.placeID)?.type != .domicile,
              now >= end, now.timeIntervalSince(end) < 40 * 60,
              !facts.shifts.contains(where: { $0.start > end && $0.start < end.addingTimeInterval(3600) }) else { return nil }
        return SmartPick("going_home", key: last.id.uuidString, title: "Dis que tu rentres", reason: "Fini à \(clock(end))", score: 71)
            .showing(.time(end))
    }

    /// Une longue journée finie se rejoue.
    private var replay: SmartPick? {
        let today: DateInterval = FactPeriods.day(now, calendar: calendar)
        let done: [SessionFact] = facts.sessions(in: today, now: now).filter { $0.end != nil && ($0.activity == .work || $0.activity == .education) }
        if facts.running != nil || done.count < 2 || hour < 17 { return nil }
        return SmartPick("day_replay", key: dayKey(now), title: "Rejoue ta journée", reason: DonneesText.plural(done.count, "session", "sessions"), score: 38)
    }

    // MARK: La semaine

    private func minutes(_ week: DateInterval) -> Int {
        return work.filter { $0.start >= week.start && $0.start < week.end }.reduce(0) { $0 + $1.minutes }
    }

    private var usesPlanning: Bool {
        let from: Date = calendar.date(byAdding: .day, value: -45, to: now) ?? now
        return work.contains(where: { $0.start > from && $0.start <= now })
    }

    private func isAway(_ week: DateInterval) -> Bool {
        return facts.leaves.contains(where: { $0.startDay <= week.start && $0.endDay >= week.end.addingTimeInterval(-86_400) })
    }

    /// Du jeudi au dimanche, rien n'est prévu après et tes semaines se répètent : elle est déjà prête, un toucher la pose.
    private var fillNextWeek: SmartPick? {
        let next: DateInterval = FactPeriods.week(now, calendar: calendar, offset: 1)
        guard weekday >= 4, minutes(next) == 0, !isAway(next), facts.contract(on: next.start, calendar: calendar) != nil else { return nil }
        let weeks: [HorWeek] = HorPatternRules.weeks(shifts: LivedShifts.habits(facts, now: now, calendar: calendar), before: now, calendar: calendar)
        guard let pattern = HorPatternRules.detect(weeks), context.refusedPattern != pattern.period else { return nil }
        let slots: [HorSlot] = HorPatternRules.suggestion(weeks, pattern: pattern, monday: next.start, calendar: calendar)
        let total: Int = slots.reduce(0) { $0 + $1.endMinutes - $1.startMinutes }
        guard total > 0 else { return nil }
        return SmartPick("pattern_detection", key: dayKey(next.start), title: "Ta semaine est prête", reason: "\(Formatting.duration(minutes: total)), comme d'habitude", score: 79, tone: .work)
    }

    /// Du jeudi au dimanche, rien n'est prévu après.
    private var scanNextWeek: SmartPick? {
        let next: DateInterval = FactPeriods.week(now, calendar: calendar, offset: 1)
        guard weekday >= 4, usesPlanning, minutes(next) == 0, !isAway(next), facts.contract(on: next.start, calendar: calendar) != nil, fillNextWeek == nil else { return nil }
        return SmartPick("planning_ocr", key: dayKey(next.start), title: "Scanne ta semaine", reason: "Rien de prévu dès \(weekdayDay(next.start))", score: 78,
                         tone: .work)
            .showing(.day(next.start))
    }

    /// Le week-end, toujours rien pour la semaine qui vient : peut-être que le planning n'a pas été donné.
    private var askPlanning: SmartPick? {
        guard weekday >= 6, scanNextWeek != nil else { return nil }
        return SmartPick("work_messages", key: dayKey(FactPeriods.week(now, calendar: calendar, offset: 1).start), title: "Demande ton planning", reason: "Le message est prêt", score: 77, tone: .work)
    }

    /// Tout est vide : une photo remplit le planning, et le reste suit.
    var firstPlanning: SmartPick? {
        guard facts.shifts.isEmpty, facts.sessions.isEmpty else { return nil }
        return SmartPick("planning_ocr", key: "premier", title: "Lis ton planning", reason: "Une photo suffit", score: 60, tone: .work)
    }

    private var nextWeek: (minutes: Int, quota: Int, week: DateInterval)? {
        let next: DateInterval = FactPeriods.week(now, calendar: calendar, offset: 1)
        guard let contract = facts.weekContract(on: next.start, calendar: calendar), contract.weeklyHours > 0, !isAway(next) else { return nil }
        let planned: Int = minutes(next)
        return planned > 0 ? (planned, Int(contract.weeklyHours * 60), next) : nil
    }

    private var dispos: SmartPick? {
        // En congé, on ne parle pas du taf d'après.
        // Un temps plein ne donne pas de dispos : ses heures arrivent avec le planning.
        guard let next = nextWeek, next.quota < 35 * 60, next.minutes <= next.quota - 120, !facts.isDayOff(now, calendar: calendar) else { return nil }
        return SmartPick("availability_planner", key: dayKey(next.week.start), title: "Envoie tes dispos", reason: "\(hours(next.minutes)) prévues sur \(hours(next.quota))",
                         score: 58, tone: .work)
            .showing(.share(Double(next.minutes) / Double(next.quota)))
    }

    /// Bien plus que le contrat, et de plus en plus : le contrat ne correspond plus.
    private var tooManyHours: SmartPick? {
        guard let contract = facts.weekContract(on: now, calendar: calendar), contract.weeklyHours > 0 else { return nil }
        let quota: Int = Int(contract.weeklyHours * 60)
        let weeks: [Int] = (1...6).map { (back: Int) -> Int in
            facts.minutes(in: FactPeriods.week(now, calendar: calendar, offset: -back), activity: .work, now: now, calendar: calendar)
        }
        let over: Int = weeks.filter { $0 >= quota + 60 }.count
        if over < 4 { return nil }
        // Embauche récente : les semaines d'avant ne comptent pas.
        let known: Int = weeks.lastIndex(where: { $0 > 0 }).map { $0 + 1 } ?? weeks.count
        return SmartPick("contract_journal", key: monthKey(now), title: "Souvent au-dessus", reason: "\(over) semaines sur \(known) au-delà de \(hours(quota))", score: 48, tone: .work)
            .showing(.bars(of: weeks.reversed()))
    }

    /// Du mercredi au samedi midi : la semaine est connue et rien n'est posé samedi soir.
    private var freeSaturday: SmartPick? {
        guard weekday >= 3, weekday < 6 || (weekday == 6 && hour < 13), usesPlanning else { return nil }
        let week: DateInterval = FactPeriods.week(now, calendar: calendar)
        let today: Date = calendar.startOfDay(for: now)
        // En arrêt, on ne propose pas de sortir.
        if facts.leaves.contains(where: { $0.isIllness && calendar.startOfDay(for: $0.startDay) <= today && calendar.startOfDay(for: $0.endDay) >= today }) { return nil }
        guard !isAway(week), minutes(week) > 0, let day = calendar.date(byAdding: .day, value: 5, to: week.start),
              let from = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day), let end = calendar.date(byAdding: .day, value: 1, to: day),
              !facts.shifts.contains(where: { $0.start < end && $0.end > from }) else { return nil }
        return SmartPick("meet_up", key: dayKey(day), title: "Samedi soir est libre", reason: "Vois avec qui", score: 36)
            .showing(.day(day))
    }

    private var balance: SmartPick? {
        guard weekday == 7, hour >= 15 else { return nil }
        let week: DateInterval = FactPeriods.week(now, calendar: calendar)
        let total: Int = facts.minutes(in: week, activity: .work, now: now, calendar: calendar) + facts.minutes(in: week, activity: .education, now: now, calendar: calendar)
        if total < 600 { return nil }
        return SmartPick("weekly_balance", key: dayKey(week.start), title: "Taf, cours, repos", reason: "\(hours(total)) cette semaine", score: 42)
            .showing(.bars(of: FactPeriods.days(in: week, calendar: calendar).map { dayMinutes($0) }))
    }

    private func dayMinutes(_ date: Date) -> Int {
        let span: DateInterval = FactPeriods.day(date, calendar: calendar)
        return facts.minutes(in: span, activity: .work, now: now, calendar: calendar) + facts.minutes(in: span, activity: .education, now: now, calendar: calendar)
    }

    /// Une nuit compte le jour où elle commence, sinon deux nuits de suite font seize heures.
    private func plannedMinutes(_ date: Date) -> Int {
        let span: DateInterval = FactPeriods.day(date, calendar: calendar)
        return facts.shifts.filter { $0.start >= span.start && $0.start < span.end && ($0.activity == .education || !PlanningWeekRules.isOnLeave($0, leaves: facts.leaves, calendar: calendar))
            && ($0.activity == .work || $0.activity == .education) }.reduce(0) { $0 + $1.minutes }
    }

    /// Dix heures ce même jour au moins deux autres semaines, faites ou prévues : les cours ne se badgent pas toujours.
    private func isUsual(_ date: Date) -> Bool {
        let weeks: [Int] = Array(-6 ... -1) + [1, 2]
        return weeks.filter { (week: Int) -> Bool in
            guard let same = calendar.date(byAdding: .day, value: 7 * week, to: date) else { return false }
            return max(dayMinutes(same), plannedMinutes(same)) >= 570
        }.count >= 2
    }

    /// Dix heures ou plus prévues le même jour, taf et cours ensemble.
    private var busyDay: SmartPick? {
        for offset in 1...6 {
            guard let date = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
            let period: DateInterval = FactPeriods.day(date, calendar: calendar)
            let total: Int = plannedMinutes(period.start)
            // Ton rythme de tous les samedis : dit deux jours avant, pas toute la semaine.
            if total >= 600 && (offset <= 2 || !isUsual(period.start)) {
                return SmartPick("load_forecast", key: dayKey(period.start), title: "Grosse journée \(dayWord(period.start))", reason: "\(hours(total)) prévues", score: 52)
            .showing(.day(period.start))
            }
        }
        return nil
    }

    // MARK: Le mois

    private var worksForMoney: Bool {
        return facts.contracts.contains(where: { $0.start <= now })
    }

    /// La fiche du mois d'avant arrive entre le 2 et le 15. Le 1er, on envoie d'abord ses heures.
    private var payslip: SmartPick? {
        guard day > 1, day <= 15, worksForMoney else { return nil }
        let before: DateInterval = FactPeriods.month(now, calendar: calendar, offset: -1)
        // Une paie du 21 au 20 : la fiche de décembre compte du 21 novembre au 20 décembre.
        let done: Int = facts.minutes(in: ArgentPeriod.interval(closingMonth: before.start, closingDay: closingDay, calendar: calendar), activity: .work, now: now, calendar: calendar)
        if done == 0 || hasSlips(for: before) { return nil }
        return SmartPick("payslip_check", key: monthKey(before.start), title: "Vérifie ta fiche \(ofMonth(before.start))", reason: "\(hours(done)) comptées",
                         score: day <= 10 ? 62 : 50, tone: .work)
    }

    /// Une fiche recopiée par employeur du mois : vérifié.
    private func hasSlips(for month: DateInterval) -> Bool {
        let parts: DateComponents = calendar.dateComponents([.year, .month], from: month.start)
        let suffix: String = String(format: "|%04d-%02d", parts.year ?? 0, parts.month ?? 0)
        let jobs: Int = Set(facts.contracts.filter { $0.start < month.end && ($0.end ?? .distantFuture) >= month.start }.map { $0.employerID }).count
        return context.filledSlips.filter { $0.hasSuffix(suffix) }.count >= max(1, jobs)
    }

    private var sendHours: SmartPick? {
        guard worksForMoney, HoursToSend.isTime(now: now, closingDay: closingDay, calendar: calendar) else { return nil }
        let month: DateInterval = HoursToSend.interval(now: now, closingDay: closingDay, calendar: calendar)
        let done: Int = facts.minutes(in: month, activity: .work, now: now, calendar: calendar)
        if done == 0 { return nil }
        return SmartPick("proof_pack", key: monthKey(month.start), title: "Tes heures \(HoursToSend.span(month, calendar: calendar) ?? ofMonth(month.start))", reason: "\(hours(done)), prêtes à envoyer", score: 60, tone: .work)
    }

    private var monthEnd: SmartPick? {
        guard day >= 18, day < monthDays - 1, worksForMoney else { return nil }
        let month: DateInterval = FactPeriods.month(now, calendar: calendar)
        let left: [ShiftFact] = work.filter { $0.start > now && $0.start < month.end }
        if left.isEmpty { return nil }
        return SmartPick("month_forecast", key: monthKey(now), title: "Ta fin de mois", reason: "\(DonneesText.plural(left.count, "créneau", "créneaux")), \(hours(left.reduce(0) { $0 + $1.minutes }))",
                         score: 45, tone: .work)
            .showing(.day(month.end.addingTimeInterval(-3600)))
    }

    // MARK: Plus loin

    private var contractEnd: SmartPick? {
        let ends: [Date] = facts.contracts.filter { $0.start <= now }.compactMap { $0.end }.filter { $0 > now }
        // La suite est déjà signée : rien à chercher.
        guard let end = ends.min(), !facts.contracts.contains(where: { ($0.start <= now && $0.end == nil) || $0.start > now }) else { return nil }
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: end)).day ?? 99
        // Un contrat de deux mois : pas dès la deuxième semaine.
        let ending: ContractFact? = facts.contracts.first { $0.end == end }
        let length: Int = ending.flatMap { calendar.dateComponents([.day], from: $0.start, to: end).day } ?? 0
        // Une mission de quelques jours ne refait pas un CV.
        if ending?.kind == .interim && length < 28 { return nil }
        // Le module Emploi parle déjà des tout derniers jours.
        if days > min(45, max(3, length / 3)) { return nil }
        return SmartPick("experience_log", key: dayKey(end), title: "Ton CV est presque prêt", reason: "Fin de contrat \(DonneesText.nearDay(end, now: now, calendar: calendar))", score: 55, tone: .work)
            .showing(.day(end))
    }

    /// Le contrat finit ce mois-ci, ou vient de finir : la dernière paie se vérifie.
    private var leaving: SmartPick? {
        guard let end = JobHunt.lastPay(facts.contracts, now: now, calendar: calendar) else { return nil }
        return SmartPick("leaving_job", key: dayKey(end.date), title: "Ta dernière paie", reason: end.reason, score: 57, tone: .work)
            .showing(.day(end.date))
    }

    private var jobHunt: SmartPick? {
        guard let end = JobHunt.lastEnd(facts.contracts, now: now, calendar: calendar) else { return nil }
        return SmartPick("job_hunt", key: dayKey(end.date), title: "Cherche la suite", reason: end.reason, score: 54, tone: .work)
            .showing(.day(end.date))
    }

    private var holiday: SmartPick? {
        let end: Date = calendar.date(byAdding: .day, value: 14, to: now) ?? now
        guard let shift = work.first(where: { $0.start > now && $0.start < end && SchoolCalendarRules.isPublicHoliday($0.start, calendar: calendar) }) else { return nil }
        let name: String = SchoolCalendarRules.holiday(on: shift.start, calendar: calendar)?.name ?? "Férié"
        return SmartPick("premium_planner", key: dayKey(shift.start), title: "\(name) au taf", reason: "\(near(shift.start)), \(hours(shift.minutes))",
                         score: 56, tone: .work, symbol: "flag.fill")
            .showing(.day(shift.start))
    }

    /// « Aujourd'hui », « Demain », sinon « Vendredi 25 ».
    private func near(_ date: Date) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Aujourd'hui" }
        if let next = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: next) { return "Demain" }
        return DonneesText.capitalized(weekdayDay(date))
    }

    /// Un créneau de révision réservé commence ou tourne : le minuteur est la suite.
    private var revising: SmartPick? {
        guard facts.running == nil,
              let block = facts.shifts.first(where: { $0.activity == .personal && $0.note == StudySlotsRules.reservedNote && $0.start <= now.addingTimeInterval(300)
                                                      && $0.end > now.addingTimeInterval(600) }) else { return nil }
        return SmartPick("focus", key: key(block.start), title: "C'est l'heure de réviser", reason: "Jusqu'à \(clock(block.end))", score: 84, tone: .study)
            .showing(.time(block.end))
    }

    private func revision(_ exam: Date?) -> SmartPick? {
        guard let exam = exam, exam > now else { return nil }
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: exam)).day ?? 99
        if days > 21 || days < 1 { return nil }
        return SmartPick("study_slots", key: dayKey(exam), title: "Cale tes révisions", reason: days == 1 ? "Examen demain" : "Examen dans \(days) jours",
                         score: days <= 7 ? 76 : 57, tone: .study)
            .showing(.day(exam))
    }

    /// Des cours détectés, mais pas d'emploi du temps : il se remplit avec eux.
    var classes: SmartPick? {
        let count: Int = Starters.classes(facts: facts, known: [], now: now, calendar: calendar).count
        if count < 2 { return nil }
        return SmartPick("school_timetable", key: "cours", title: "Pose tes cours", reason: "\(count) déjà suivis", score: 58, tone: .study)
    }

    /// Deux employeurs en même temps : les heures et le brut de chacun.
    private var twoJobs: SmartPick? {
        let names: [String] = facts.liveJobs(on: now, calendar: calendar).compactMap { $0.employerID == nil ? nil : $0.employerName }.filter { !$0.isEmpty }
        if names.count < 2 { return nil }
        return SmartPick("multi_employer", key: names.sorted().joined(separator: "+"), title: "Tes \(names.count) jobs", reason: names.prefix(2).joined(separator: " et "), score: 34, tone: .work)
    }

    /// Deux lieux de taf dans le mois.
    private var twoPlaces: SmartPick? {
        let from: Date = calendar.date(byAdding: .day, value: -30, to: now) ?? now
        var names: [String] = []
        for s in facts.sessions where s.activity == .work && s.start >= from {
            if let name = facts.place(s.placeID)?.name, !names.contains(name) { names.append(name) }
        }
        if names.count < 2 { return nil }
        return SmartPick("travel_cost", key: names.sorted().joined(separator: "+"), title: "Le coût de tes trajets", reason: names.prefix(2).joined(separator: " et "), score: 30)
    }

    // MARK: À découvrir

    /// Une fonction jamais ouverte par jour, seulement quand il y a de quoi la remplir.
    func discoveries(seen: Set<String>, hidden: Set<String>, hasWidget: Bool) -> [SmartPick] {
        let done: [SessionFact] = facts.sessions.filter { $0.isConfirmed && $0.end != nil && ($0.activity == .work || $0.activity == .education) }
        guard let first = done.first else { return [] }
        // Les semaines où t'as vraiment quelque chose, celle en cours à part : après un contrat fini, elles n'avancent plus.
        let thisWeek: Date = FactPeriods.week(now, calendar: calendar).start
        let weeks: Int = Set(done.filter { $0.start < thisWeek }.map { FactPeriods.week($0.start, calendar: calendar).start }).count
        let count: String = DonneesText.plural(done.count, "session", "sessions")
        var pool: [SmartPick] = []
        let coming: Int = work.filter { $0.start > now }.count
        if !hasWidget && coming >= 3 {
            pool.append(SmartPick("live_activity_widgets", key: "neuf", title: "Ton planning en widget", reason: "\(coming) créneaux à venir", score: 20))
        }
        if done.count >= 5 { pool.append(SmartPick("day_replay", key: "neuf", title: "Rejoue une journée", reason: "\(count) en mémoire", score: 20)) }
        if done.count >= 8, worksForMoney { pool.append(SmartPick("true_hourly_rate", key: "neuf", title: "Ton vrai taux horaire", reason: "Trajets compris", score: 20)) }
        if done.count >= 10 { pool.append(SmartPick("trophees", key: "neuf", title: "Tes trophées", reason: "\(count) déjà comptées", score: 20)) }
        let month: DateInterval = FactPeriods.month(now, calendar: calendar)
        let towers: Int = Set(done.filter { $0.start >= month.start && $0.start < month.end }.map { calendar.startOfDay(for: $0.start) }).count
        if towers >= 5 { pool.append(SmartPick("heatmap", key: "neuf", title: "Ta ville du mois", reason: "\(towers) immeubles", score: 20)) }
        if let stage = InternPay.current(facts, now: now, calendar: calendar), InternPay.of(stage, facts: facts, now: now, calendar: calendar).isDue {
            pool = [SmartPick("internship_log", key: "neuf", title: "Ton stage doit être payé", reason: "Plus de deux mois", score: 30)]
        }
        if weeks >= 4 { pool.append(SmartPick("regularity", key: "neuf", title: "Es-tu régulier ?", reason: "\(weeks) semaines comparées", score: 20)) }
        // Sans rythme, l'écran n'aurait rien à dire.
        let rhythm: [HorWeek] = HorPatternRules.weeks(shifts: LivedShifts.habits(facts, now: now, calendar: calendar), before: now, calendar: calendar)
        if weeks >= 6, HorPatternRules.detect(rhythm) != nil, facts.lastDay().map({ $0.addingTimeInterval(86_400) > now }) ?? true { pool.append(SmartPick("pattern_detection", key: "neuf", title: "Tes habitudes de planning", reason: "Sur \(rhythm.count) semaines", score: 20)) }
        if weeks >= 8 { pool.append(SmartPick("self_compare", key: "neuf", title: "Toi, avant et maintenant", reason: "Depuis \(DonneesText.months[calendar.component(.month, from: first.start) - 1])", score: 20)) }
        let fresh: [SmartPick] = pool.filter { !seen.contains($0.moduleID) && !hidden.contains($0.id) }
        if fresh.isEmpty { return [] }
        let turn: Int = calendar.ordinality(of: .day, in: .era, for: now) ?? 0
        return [fresh[turn % fresh.count]]
    }

    // MARK: Textes

    private func key(_ date: Date) -> String { return String(Int(date.timeIntervalSince1970)) }

    private func dayKey(_ date: Date) -> String {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    private func monthKey(_ date: Date) -> String {
        let c: DateComponents = calendar.dateComponents([.year, .month], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)"
    }

    private func clock(_ date: Date) -> String { return Formatting.clock(date, calendar: calendar) }

    private func hours(_ minutes: Int) -> String {
        return DonneesText.glued(minutes % 60 == 0 ? "\(minutes / 60) h" : Formatting.duration(minutes: minutes))
    }

    /// « de décembre », « d'avril ».
    private func ofMonth(_ date: Date) -> String {
        let name: String = DonneesText.months[max(0, min(11, calendar.component(.month, from: date) - 1))]
        return "aeiou".contains(name.prefix(1)) ? "d'\(name)" : "de \(name)"
    }

    /// « lundi 28 ».
    private func weekdayDay(_ date: Date) -> String {
        let name: String = DonneesText.weekdays[max(0, min(6, calendar.component(.weekday, from: date) - 1))]
        let number: Int = calendar.component(.day, from: date)
        return "\(name) \(number == 1 ? "1er" : String(number))"
    }

    /// « demain », sinon le jour de la semaine.
    private func dayWord(_ date: Date) -> String {
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day ?? 0
        return days == 1 ? "demain" : DonneesText.weekdays[max(0, min(6, calendar.component(.weekday, from: date) - 1))]
    }
}

/// Une fonction ouverte, et quand.
struct ToolVisit: Equatable {
    let id: String
    let date: Date
}

/// Ce que tu ouvres d'habitude à ce moment de la semaine. Gardé sur le téléphone, effacé avec le reste.
enum ToolHabits {
    static let key: String = "plt.tools.visits"
    static let memory: Int = 240
    /// Trois fois au même moment, sur trois jours différents : c'est une habitude.
    static let minimum: Int = 3
    static let window: Int = 2

    static func decode(_ raw: String) -> [ToolVisit] {
        return raw.split(separator: "\n").compactMap { (line: Substring) -> ToolVisit? in
            let parts: [Substring] = line.split(separator: "|")
            guard parts.count == 2, let time = TimeInterval(parts[1]) else { return nil }
            return ToolVisit(id: ToolMerges.host(of: String(parts[0])), date: Date(timeIntervalSince1970: time))
        }
    }

    /// Rouvrir la même fonction dans les cinq minutes ne compte pas deux fois.
    static func adding(_ opened: String, at now: Date, to raw: String) -> String {
        let id: String = ToolMerges.host(of: opened)
        var list: [ToolVisit] = decode(raw)
        if list.contains(where: { $0.id == id && abs(now.timeIntervalSince($0.date)) < 300 }) { return raw }
        list.append(ToolVisit(id: id, date: now))
        return list.suffix(memory).map { "\($0.id)|\(Int($0.date.timeIntervalSince1970))" }.joined(separator: "\n")
    }

    static func record(_ id: String, defaults: UserDefaults = UserDefaults.standard, now: Date = Date()) {
        defaults.set(adding(id, at: now, to: defaults.string(forKey: key) ?? ""), forKey: key)
    }

    /// Même jour de la semaine, à deux heures près, depuis deux mois.
    static func usual(_ visits: [ToolVisit], active: Set<String>, now: Date, calendar: Calendar) -> [SmartPick] {
        let from: Date = calendar.date(byAdding: .day, value: -60, to: now) ?? now
        let today: Date = calendar.startOfDay(for: now)
        let weekday: Int = calendar.component(.weekday, from: now)
        let hour: Int = calendar.component(.hour, from: now)
        var days: [String: Set<Date>] = [:]
        for v in visits where v.date >= from && v.date < today && active.contains(v.id) && calendar.component(.weekday, from: v.date) == weekday {
            if abs(calendar.component(.hour, from: v.date) - hour) <= window { days[v.id, default: []].insert(calendar.startOfDay(for: v.date)) }
        }
        // Déjà ouverte aujourd'hui : c'est fait.
        let done: Set<String> = Set(visits.filter { $0.date >= today }.map { $0.id })
        let name: String = DonneesText.weekdays[weekday - 1]
        return days.filter { $0.value.count >= minimum && !done.contains($0.key) }
            .sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
            .prefix(2)
            .map { (item: (key: String, value: Set<Date>)) -> SmartPick in
                SmartPick(item.key, key: "habitude-\(Int(today.timeIntervalSince1970))", title: ModuleRegistry.definition(for: item.key)?.title ?? item.key,
                          reason: "Comme chaque \(name)", score: 64)
            }
    }
}
