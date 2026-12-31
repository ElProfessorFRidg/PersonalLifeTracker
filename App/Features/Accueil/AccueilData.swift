import Foundation

/// Tout ce que l'Accueil affiche, calculé une fois par passage (30 s), jamais dans la vue qui bat la seconde.
/// Les totaux ne comptent que les sessions confirmées, comme les Stats et la Paie.
struct AccueilData {
    /// Assez loin pour le prochain taf et les conflits avec les cours.
    static let horizonDays: Int = ClassWorkRules.horizonDays

    let now: Date
    let calendar: Calendar
    let facts: AppFacts
    let slots: [AccueilSlot]
    let segments: [DialSegment]
    let summary: String
    let work: ActivityDayTotal
    let study: ActivityDayTotal
    /// Le service entier quand il vient de finir après minuit, nil sinon.
    let nightSeconds: Int?
    let idle: AccueilIdle
    let week: AccueilWeek
    /// Prévu la semaine prochaine, nil sans rien au planning.
    let nextWeek: AccueilWeek?
    let monthSeconds: Int
    /// Un jour du mois de paie montré.
    let monthDate: Date
    /// Net estimé du mois, nil sans module Paie ou sans taux.
    let monthNetCents: Int?
    /// Net estimé de la session en cours, nil si rien ne tourne ou si elle n'est pas confirmée.
    let liveNetCents: Int?
    /// Net estimé du taf d'aujourd'hui, nil sans taf fait ou sans taux.
    let todayNetCents: Int?
    /// Planning avec les journées de cours en un bloc, pour la fin prévue de la session en cours.
    let planned: [ShiftFact]
    let nextWork: AccueilSlot?
    /// Prochaine journée de cours en un bloc, dans les trois jours, avec sa première matière.
    let nextSchoolDay: AccueilSlot?
    /// Premier taf posé sur un cours, pas encore tranché.
    let conflict: ClassWorkConflict?
    /// Rétro à proposer et chiffre du jour, nil sans le module Bilans.
    let retro: RetroOffer?
    let chiffre: ChiffreDuJour?
    /// Phrases tirées de tes habitudes, pour le haut de l'écran.
    let lexique: [String]
    /// Le ticket du taf qui vient de finir, nil sinon.
    let ticket: ShiftTicket?
    /// Les 7 prochains jours, et les dates à ne pas rater.
    /// Les sessions qui peuvent demander une réponse, la plus récente d'abord.
    let candidates: [NowCandidate]
    let days: [UpcomingDay]
    let events: [UpcomingEvent]

    /// Ton prochain créneau d'habitude dans les sept jours, si rien n'est prévu avant.
    let usual: ShiftFact?

    // Trois lectures de tout l'historique : refaites quand une donnée change, pas toutes les 30 s.
    private static let keptLines: Kept<SlowKey, [String]> = Kept()
    private static let keptUsual: Kept<SlowKey, [ShiftFact]> = Kept()
    private static let keptRetro: Kept<SlowKey, RetroOffer?> = Kept()
    private static let keptTicket: Kept<SlowKey, ShiftTicket?> = Kept()
    private static let keptChiffre: Kept<SlowKey, ChiffreDuJour?> = Kept()

    init(facts: AppFacts, snapshot: EcoleSnapshot, active: Set<String>, openedRetros: Set<String> = [], hiddenRetros: Set<String> = [], now: Date,
         calendar: Calendar) {
        self.now = now
        self.calendar = calendar
        self.facts = facts
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: snapshot, active: active,
                                                      from: calendar.startOfDay(for: now), days: AccueilData.horizonDays, calendar: calendar)
        // Un créneau posé un jour de congé n'est pas le prochain.
        let expected: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts
        let slots: [AccueilSlot] = AccueilRules.slots(shifts: expected, classes: classes)
        self.slots = slots
        planned = ClassDayRules.planned(expected, classes: classes, from: calendar.startOfDay(for: now), calendar: calendar)
        // Avec les cours de l'emploi du temps : « rien ce matin » doit être vrai.
        var known: AppFacts = facts
        known.shifts = planned
        lexique = AccueilData.keptLines(SlowKey(known, now: now, every: 300, calendar: calendar)) {
            Lexique.lines(facts: known, now: now, calendar: calendar)
        }
        segments = AccueilRules.dial(sessions: facts.sessions, slots: slots, now: now, calendar: calendar)
        candidates = facts.sessions.reversed().map { (s: SessionFact) -> NowCandidate in
            NowCandidate(id: s.id, start: s.start, end: s.end, hasUnresolvedDoubt: s.hasDoubt,
                         needsConfirmation: DaySummary.asksConfirmation(isConfirmed: s.isConfirmed, start: s.start, now: now),
                         isCounted: s.activity == .work || s.activity == .education)
        }
        summary = AccueilRules.dialSummary(sessions: facts.sessions, slots: slots, now: now, calendar: calendar)
        // Le jour, la semaine et le mois : le reste de l'historique ne change aucun de ces totaux.
        let oldest: Date = min(FactPeriods.month(now, calendar: calendar).start, FactPeriods.week(now, calendar: calendar).start)
        let confirmed: [DaySessionInput] = facts.sessions.filter { $0.isConfirmed && ($0.end ?? now) > oldest }.map { (s: SessionFact) -> DaySessionInput in
            return DaySessionInput(id: s.id, start: s.start, end: s.end, activity: s.activity, chosenStart: s.chosenStart,
                                   chosenEnd: s.chosenEnd, unpaid: s.unpaid)
        }
        let work: ActivityDayTotal = DaySummary.total(activity: .work, day: now, inputs: confirmed, base: facts.base, now: now, calendar: calendar)
        let study: ActivityDayTotal = DaySummary.total(activity: .education, day: now, inputs: confirmed, base: facts.base, now: now, calendar: calendar)
        self.work = work
        self.study = study
        let nightSeconds: Int? = AccueilRules.lateNight(facts, now: now, calendar: calendar).map { $0.countedMinutes(base: facts.base, now: now, calendar: calendar) * 60 }
        self.nightSeconds = nightSeconds
        // « Non » à « Tu y es ? » : le créneau n'attend plus rien.
        let refused: Set<String> = Set(PlannedWorkDismissals.decode(UserDefaults.standard.data(forKey: PlannedWorkDismissals.key) ?? Data()).keys)
        idle = AccueilRules.idle(slots: slots.filter { !$0.isRefused(refused) }, sessions: facts.sessions, workSeconds: nightSeconds ?? work.seconds, studySeconds: study.seconds,
                                 tracksClasses: AccueilRules.tracksClasses(facts, now: now),
                                 now: now, calendar: calendar)
        let next: Date = slots.first(where: { $0.start > now })?.start ?? .distantFuture
        usual = AccueilData.keptUsual(SlowKey(facts, now: now, every: 300, calendar: calendar)) {
            LivedShifts.likely(facts, from: now, days: 7, now: now, calendar: calendar)
        }.first(where: { $0.start > now && $0.start < next })
        var current: AccueilWeek = AccueilRules.week(facts: facts, confirmed: confirmed, now: now, calendar: calendar)
        let monday: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        current.waitingMinutes = HoursWaiting.byWeek(facts: facts, from: monday, count: 1, now: now, calendar: calendar)[monday] ?? 0
        week = current
        nextWeek = AccueilRules.nextWeek(facts: facts, now: now, calendar: calendar)
        var monthWork: Int = StatsAggregator.aggregate(period: .month, reference: now, inputs: confirmed, base: facts.base,
                                                       now: now, calendar: calendar).workSeconds
        var month: Date = now
        nextWork = slots.first(where: { $0.activity == .work && $0.start > now })
        nextSchoolDay = AccueilRules.nextSchoolDay(planned: planned, slots: slots, now: now)
        conflict = ClassWorkRules.conflicts(shifts: expected, classes: classes, now: now)
            .first(where: { !snapshot.decidedConflicts.contains($0.id) })
        let hasRecaps: Bool = active.contains("recaps")
        retro = !hasRecaps ? nil : AccueilData.keptRetro(SlowKey(facts, now: now, every: 900, calendar: calendar, extra: [openedRetros, hiddenRetros])) {
            RetroRules.offer(facts: facts, opened: openedRetros, hidden: hiddenRetros, now: now, calendar: calendar)
        }
        chiffre = !hasRecaps ? nil : AccueilData.keptChiffre(SlowKey(facts, now: now, every: 900, calendar: calendar)) {
            ChiffreDuJourRules.today(facts: facts, now: now, calendar: calendar)
        }

        let jobs: [ArgentJob] = active.contains("pay") ? ArgentJob.every(facts: facts, during: FactPeriods.month(now, calendar: calendar), now: now, calendar: calendar).filter { $0.hasRate } : []
        if !jobs.isEmpty {
            var monthNet: Int = 0
            // Paie clôturée le 25 : les heures et l'argent de cette ligne couvrent les mêmes jours, comme dans Paie.
            let closings: [String: Int] = PayMonth.closings(isActive: active.contains("pay_period"))
            let isShifted: Bool = jobs.contains { (closings[$0.employerKey] ?? 0) > 0 }
            var shifted: Int = 0
            var todayNet: Int = 0
            for job in jobs {
                let config: ArgentConfig = ArgentConfig.load(facts: facts, job: job)
                let period: DateInterval = PayMonth.interval(job.employerKey, closings: closings, now: now, calendar: calendar)
                monthNet += ArgentMonthlyPay.estimate(job: job, config: config, base: facts.base, interval: period, now: now, calendar: calendar).netCents
                if isShifted {
                    shifted += ArgentEstimate.compute(sessions: job.sessions, rates: job.rates, config: config, base: facts.base, interval: period,
                                                      periodicPremiums: false, now: now, calendar: calendar).seconds
                    month = ArgentPeriod.closingMonth(of: period, calendar: calendar)
                }
                if work.seconds == 0 { continue }
                todayNet += ArgentEstimate.compute(sessions: job.paid, rates: job.rates, config: config, base: facts.base,
                                                   interval: FactPeriods.day(now, calendar: calendar), periodicPremiums: false,
                                                   now: now, calendar: calendar).netCents
            }
            monthNetCents = monthNet
            if isShifted { monthWork = shifted }
            todayNetCents = work.seconds == 0 ? nil : todayNet
            // Un seul job tourne à la fois : les autres n'ont pas de session en cours.
            liveNetCents = jobs.lazy.compactMap { (job: ArgentJob) -> Int? in
                ArgentLive.gain(job: job, config: ArgentConfig.load(facts: facts, job: job), base: facts.base, now: now, calendar: calendar)?.netCents
            }.first
        } else {
            monthNetCents = nil
            liveNetCents = nil
            todayNetCents = nil
        }

        monthSeconds = monthWork
        monthDate = month

        let done: SessionFact? = ShiftTicket.fresh(in: facts, now: now, calendar: calendar)
        ticket = done.flatMap { (session: SessionFact) -> ShiftTicket? in
            AccueilData.keptTicket(SlowKey(facts, now: now, every: 3600, calendar: calendar, extra: [active])) {
                ShiftTicket.make(session, facts: facts, isPayActive: active.contains("pay"), now: now, calendar: calendar)
            }
        }

        let hasClasses: Bool = !classes.isEmpty || facts.places.contains(where: { $0.type == .cours })
        var coming: UpcomingInput = UpcomingInput(now: now, calendar: calendar, planned: planned, leaves: facts.leaves,
                                                  doneWork: work.seconds / 60, doneStudy: study.seconds / 60)
        if hasClasses && active.contains("school_calendar") { coming.breaks = snapshot.breaks }
        coming.zone = snapshot.zone
        if active.contains("exam_mode") { coming.exams = snapshot.examPeriod }
        if active.contains("homework") { coming.homework = Homeworks.open(HomeworkData.load()) }
        if active.contains(Todos.moduleID) { coming.todos = Todos.open(TodosData.load()) }
        if active.contains(Driving.moduleID) { coming.lessons = DrivingData.load().lessons }
        if active.contains("big_day") { coming.bigDays = BigDaysData.load().days }
        coming.contractEnd = facts.job(on: now, calendar: calendar)?.end
        if active.contains("pay_date") {
            let rules: [String: ArgentPayDayRule] = ArgentPayDateData.load().rules
            let paid: [ArgentJob] = jobs.isEmpty ? [ArgentJob.from(facts: facts, now: now, calendar: calendar)] : jobs
            coming.payday = paid.compactMap { (job: ArgentJob) -> Date? in
                rules[job.employerKey].map { (rule: ArgentPayDayRule) -> Date in ArgentPayDay.next(after: now, rule: rule, calendar: calendar).date }
            }.min()
        }
        days = UpcomingRules.days(coming)
        events = UpcomingRules.events(coming)
    }

    var nowHour: Double {
        return DialMath.hour(of: now, day: now, calendar: calendar)
    }

    /// Rien de fait ni de prévu aujourd'hui : le cadran serait vide, le prochain rendez-vous prend sa place.
    var isRestDay: Bool { return segments.isEmpty }

    /// Quelque chose à dire des jours qui viennent.
    var hasUpcoming: Bool { return !events.isEmpty || days.contains(where: { !$0.isEmpty }) }

    /// Modules dont l'Accueil dit déjà la même chose plus haut : la carte du conflit, et les fériés et vacances des 7 prochains jours.
    var saidModules: Set<String> {
        var said: Set<String> = conflict == nil ? [] : ["class_work_tradeoff"]
        if hasUpcoming { said.formUnion(["holiday_outlook", "school_calendar"]) }
        return said
    }

    /// Vrai s'il n'y a qu'un lieu de ce type : inutile d'écrire son nom.
    func isOnlyPlace(_ place: PlaceFact?) -> Bool {
        guard let place = place else { return true }
        return facts.places.filter { $0.type == place.type }.count == 1
    }

    /// Nom du lieu d'un créneau, sinon sa matière, sinon son type.
    func name(_ slot: AccueilSlot) -> String {
        if let place = facts.place(slot.placeID)?.name, !place.isEmpty, slot.label.isEmpty { return place }
        return slot.label.isEmpty ? slot.activity.title : slot.label
    }

    func reading(hour: Double) -> DialReading {
        return AccueilRules.reading(hour: hour, sessions: facts.sessions, slots: slots, now: now, calendar: calendar, name: name)
    }

    /// Fin prévue déjà passée d'une session en cours : c'est sûrement l'heure à noter. nil sinon.
    func overdueEnd(start: Date, activity: ActivityType) -> Date? {
        return DaySummary.overdueEnd(start: start, activity: activity, shifts: planned, now: now)
    }

    /// Vrai quand le cadran montre déjà ce créneau : inutile de le répéter plus bas.
    func isOnDial(_ slot: AccueilSlot, isRunning: Bool) -> Bool {
        guard !isRunning, case .next(let shown) = idle else { return false }
        return shown == slot || (slot.activity == .education && shown.activity == .education && shown.start == slot.start)
    }

    func isHoliday(_ slot: AccueilSlot) -> Bool {
        return SchoolCalendarRules.isPublicHoliday(slot.start, calendar: calendar)
    }
}
