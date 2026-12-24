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
    let idle: AccueilIdle
    let week: AccueilWeek
    /// Prévu la semaine prochaine, nil sans rien au planning.
    let nextWeek: AccueilWeek?
    let monthSeconds: Int
    /// Net estimé du mois, nil sans module Paie ou sans taux.
    let monthNetCents: Int?
    /// Net estimé de la session en cours, nil si rien ne tourne ou si elle n'est pas confirmée.
    let liveNetCents: Int?
    /// Planning avec les journées de cours en un bloc, pour la fin prévue de la session en cours.
    let planned: [ShiftFact]
    let nextWork: AccueilSlot?
    /// Prochaine journée de cours en un bloc, dans les trois jours, avec sa première matière.
    let nextSchoolDay: AccueilSlot?
    /// Premier taf posé sur un cours, pas encore tranché.
    let conflict: ClassWorkConflict?
    /// Rétro à proposer et chiffre du jour, nil sans le module Bilans.
    let retro: Retro?
    let chiffre: ChiffreDuJour?

    init(facts: AppFacts, snapshot: EcoleSnapshot, active: Set<String>, retroSeen: Set<String> = [], now: Date, calendar: Calendar) {
        self.now = now
        self.calendar = calendar
        self.facts = facts
        let classes: [ClassSlot] = EcoleClasses.slots(facts: facts, snapshot: snapshot, active: active,
                                                      from: calendar.startOfDay(for: now), days: AccueilData.horizonDays, calendar: calendar)
        let slots: [AccueilSlot] = AccueilRules.slots(shifts: facts.shifts, classes: classes)
        self.slots = slots
        planned = ClassDayRules.planned(facts.shifts, classes: classes, from: calendar.startOfDay(for: now), calendar: calendar)
        segments = AccueilRules.dial(sessions: facts.sessions, slots: slots, now: now, calendar: calendar)
        summary = AccueilRules.dialSummary(sessions: facts.sessions, slots: slots, now: now, calendar: calendar)
        let confirmed: [DaySessionInput] = facts.sessions.filter { $0.isConfirmed }.map { (s: SessionFact) -> DaySessionInput in
            return DaySessionInput(id: s.id, start: s.start, end: s.end, activity: s.activity, chosenStart: s.chosenStart,
                                   chosenEnd: s.chosenEnd, unpaid: s.unpaid)
        }
        let work: ActivityDayTotal = DaySummary.total(activity: .work, day: now, inputs: confirmed, base: facts.base, now: now, calendar: calendar)
        let study: ActivityDayTotal = DaySummary.total(activity: .education, day: now, inputs: confirmed, base: facts.base, now: now, calendar: calendar)
        self.work = work
        self.study = study
        idle = AccueilRules.idle(slots: slots, sessions: facts.sessions, workSeconds: work.seconds, studySeconds: study.seconds,
                                 now: now, calendar: calendar)
        var current: AccueilWeek = AccueilRules.week(facts: facts, confirmed: confirmed, now: now, calendar: calendar)
        let monday: Date = PlanningRules.weekStart(for: now, calendar: calendar)
        current.waitingMinutes = HoursWaiting.byWeek(facts: facts, from: monday, count: 1, now: now, calendar: calendar)[monday] ?? 0
        week = current
        nextWeek = AccueilRules.nextWeek(facts: facts, now: now, calendar: calendar)
        monthSeconds = StatsAggregator.aggregate(period: .month, reference: now, inputs: confirmed, base: facts.base,
                                                 now: now, calendar: calendar).workSeconds
        nextWork = slots.first(where: { $0.activity == .work && $0.start > now })
        nextSchoolDay = AccueilRules.nextSchoolDay(planned: planned, slots: slots, now: now)
        conflict = ClassWorkRules.conflicts(shifts: facts.shifts, classes: classes, now: now)
            .first(where: { !snapshot.decidedConflicts.contains($0.id) })
        let hasRecaps: Bool = active.contains("recaps")
        retro = hasRecaps ? RetroRules.waiting(facts: facts, seen: retroSeen, now: now, calendar: calendar) : nil
        chiffre = hasRecaps ? ChiffreDuJourRules.today(facts: facts, now: now, calendar: calendar) : nil

        let job: ArgentJob = active.contains("pay") ? ArgentJob.from(facts: facts, now: now, calendar: calendar) : ArgentJob()
        if job.hasRate {
            let config: ArgentConfig = ArgentConfig.load(facts: facts, job: job)
            monthNetCents = ArgentMonthlyPay.estimate(job: job, config: config, base: facts.base, interval: FactPeriods.month(now, calendar: calendar),
                                                      now: now, calendar: calendar).netCents
            liveNetCents = ArgentLive.gain(job: job, config: config, base: facts.base, now: now, calendar: calendar)?.netCents
        } else {
            monthNetCents = nil
            liveNetCents = nil
        }
    }

    var nowHour: Double {
        return DialMath.hour(of: now, day: now, calendar: calendar)
    }

    /// Rien de fait ni de prévu aujourd'hui : le cadran serait vide, le prochain rendez-vous prend sa place.
    var isRestDay: Bool { return segments.isEmpty }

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
