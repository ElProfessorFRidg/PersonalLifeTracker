import Foundation

// Valeurs affichées sur les favoris de l'onglet Outils. Pur : Foundation seulement.
// Chaque valeur reprend le calcul de l'écran qu'elle ouvre. Pas de donnée : pas de valeur, jamais un zéro inventé.

/// Ce qu'une fonction a à dire maintenant.
struct OutilsValue: Equatable {
    /// Le chiffre : « 8 h 30 », « ≈ 412 € », « 08:00 ».
    let text: String
    /// Ce que c'est, en deux ou trois mots.
    let caption: String
    /// L'activité dont parle la valeur, nil si aucune.
    var activity: ActivityType? = nil
    /// Avancement à dessiner, dans la même unité pour les trois.
    var done: Double? = nil
    var planned: Double = 0
    var target: Double? = nil
}

enum OutilsValues {
    /// Un cours est « bientôt » quand il commence dans les 14 h : ce soir pour demain matin.
    static let soonHours: Double = 14

    /// Heures du contrat cette semaine : fait sur quota. Les sessions à confirmer sont dites, jamais comptées. Nil sans contrat en cours.
    static func contractHours(facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        guard let contract = facts.contract(on: now, calendar: calendar), contract.weeklyHours > 0 else { return nil }
        let sessions: [HoursSessionInput] = facts.sessions.filter { $0.activity == .work }.map { (s: SessionFact) -> HoursSessionInput in
            let kept = SessionDurations.worked(base: facts.base, start: s.start, end: s.end, chosenStart: s.chosenStart,
                                               chosenEnd: s.chosenEnd, unpaid: s.unpaid, now: now, calendar: calendar)
            return HoursSessionInput(start: s.start, end: s.end, minutes: kept.isProvisional ? nil : kept.seconds / 60, isConfirmed: s.isConfirmed)
        }
        let planned: [HoursPlannedShift] = facts.shifts
            .filter { $0.activity == .work && ($0.employerID == nil || $0.employerID == contract.employerID) }
            .filter { !PlanningWeekRules.isOnLeave($0, leaves: facts.leaves, calendar: calendar) }
            .map { HoursPlannedShift(start: $0.start, end: $0.end) }
        let input: HoursContractInput = HoursContractInput(weeklyMinutes: Int((contract.weeklyHours * 60).rounded()), start: contract.start, end: contract.end)
        let report: ContractHoursReport = ContractHoursBalance.report(contract: input, sessions: sessions, planned: planned,
                                                                     today: now, rule: .unknown, calendar: calendar)
        guard let week = report.current else { return nil }
        let waiting: String = week.pendingCount == 0 ? "" : ", \(week.pendingCount) à confirmer"
        return OutilsValue(text: ContractHoursText.hours(week.doneMinutes), caption: "sur \(ContractHoursText.hours(week.quotaMinutes))\(waiting)",
                           activity: .work, done: Double(week.doneMinutes), planned: Double(week.plannedRemainingMinutes),
                           target: Double(week.quotaMinutes))
    }

    /// Net estimé du mois, même calcul que l'écran Paie. Nil sans taux ou sans heures.
    static func pay(facts: AppFacts, config: ArgentConfig, job: ArgentJob, now: Date, calendar: Calendar, money: (Double) -> String) -> OutilsValue? {
        if !job.hasRate { return nil }
        let estimate: ArgentEstimate = ArgentEstimate.compute(sessions: job.sessions, rates: job.rates, config: config, base: facts.base,
                                                              interval: FactPeriods.month(now, calendar: calendar), now: now, calendar: calendar)
        if estimate.seconds == 0 { return nil }
        return OutilsValue(text: "≈ \(money(PayMath.units(fromCents: estimate.netCents)))", caption: "net ce mois", activity: .work)
    }

    /// Prochain cours : l'heure, puis le jour et la matière.
    static func nextClass(_ classes: [ClassSlot], now: Date, calendar: Calendar) -> OutilsValue? {
        guard let next = classes.first(where: { $0.start > now }) else { return nil }
        return OutilsValue(text: Formatting.clock(next.start, calendar: calendar),
                           caption: "\(day(next.start, now: now, calendar: calendar)), \(next.title)", activity: .education)
    }

    /// Fin de la session en cours, d'après le planning (exacte) ou l'habitude (≈). Nil si elle est déjà passée.
    static func endOfDay(facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        guard let session = facts.running,
              let end = QuoCountdownRules.expectedEnd(for: session, facts: facts, calendar: calendar, now: now), end.date > now else { return nil }
        let clock: String = Formatting.clock(end.date, calendar: calendar)
        return OutilsValue(text: end.isPlanned ? clock : "≈ \(clock)", caption: "fin \(end.isPlanned ? "prévue" : "habituelle")", activity: session.activity,
                           done: now.timeIntervalSince(session.start) / 60, target: end.date.timeIntervalSince(session.start) / 60)
    }

    /// Demi-journées libres de la semaine prochaine.
    static func freeSlots(_ statuses: [[EchAvailability]]) -> OutilsValue? {
        let all: [EchAvailability] = statuses.flatMap { $0 }
        if all.isEmpty { return nil }
        let free: Int = all.filter { $0 == .free }.count
        return OutilsValue(text: "\(free)", caption: "\(free > 1 ? "moments libres" : "moment libre") la semaine prochaine")
    }

    /// Taf prévu la semaine prochaine. Nil si rien n'est planifié.
    static func nextWeekLoad(facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        let week: DateInterval = FactPeriods.week(now, calendar: calendar, offset: 1)
        let total: Int = HorLoadRules.load(shifts: facts.shifts.filter { $0.activity == .work }, monday: week.start, calendar: calendar).total
        if total == 0 { return nil }
        return OutilsValue(text: Formatting.duration(minutes: total), caption: "la semaine prochaine", activity: .work)
    }

    /// Prochain congé posé, aujourd'hui compris.
    static func nextLeave(facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        let today: Date = calendar.startOfDay(for: now)
        guard let leave = facts.leaves.filter({ calendar.startOfDay(for: $0.endDay) >= today }).min(by: { $0.startDay < $1.startDay }) else { return nil }
        if calendar.startOfDay(for: leave.startDay) <= today { return OutilsValue(text: "En cours", caption: "congé") }
        return OutilsValue(text: Formatting.formatter("d MMM", calendar: calendar).string(from: leave.startDay), caption: "prochain congé")
    }

    /// Prochain jour férié dans les deux mois.
    static func nextHoliday(now: Date, calendar: Calendar) -> OutilsValue? {
        let today: Date = calendar.startOfDay(for: now)
        let year: Int = calendar.component(.year, from: now)
        let all: [PublicHoliday] = [year, year + 1].flatMap { SchoolCalendarRules.publicHolidays(year: $0, calendar: calendar) }
        guard let next = all.filter({ $0.day >= today }).min(by: { $0.day < $1.day }),
              let days = calendar.dateComponents([.day], from: today, to: next.day).day, days <= 60 else { return nil }
        return OutilsValue(text: inDays(days), caption: next.name)
    }

    /// Jour de paie réglé dans l'app.
    static func payDay(rule: ArgentPayDayRule?, now: Date, calendar: Calendar) -> OutilsValue? {
        guard let rule = rule else { return nil }
        let next: Date = ArgentPayDay.next(after: now, rule: rule, calendar: calendar).date
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: next).day ?? 0
        return OutilsValue(text: inDays(days), caption: "prochaine paie", activity: .work)
    }

    /// Jours avant la fin du contrat en cours, quand elle est dans les trois mois.
    static func contractEnd(facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        let today: Date = calendar.startOfDay(for: now)
        guard let end = facts.contract(on: now, calendar: calendar)?.end,
              let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: end)).day, (0...90).contains(days) else { return nil }
        return OutilsValue(text: inDays(days), caption: "fin de contrat", activity: .work)
    }

    private static func inDays(_ days: Int) -> String {
        if days <= 0 { return "Aujourd'hui" }
        return days == 1 ? "Demain" : "\(days) jours"
    }

    /// Sessions qui attendent une réponse. Nil quand tout est clair.
    static func toConfirm(facts: AppFacts) -> OutilsValue? {
        let count: Int = QuoBriefRules.pendingCount(facts: facts)
        return count == 0 ? nil : OutilsValue(text: "\(count)", caption: "à confirmer")
    }

    /// Fiabilité de la semaine sur 100.
    static func trust(facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        guard let report = DataTrustRules.period(FactPeriods.week(now, calendar: calendar), facts: facts, now: now, calendar: calendar) else { return nil }
        return OutilsValue(text: "\(report.score)", caption: "sur 100 cette semaine", done: Double(report.score), target: 100)
    }

    /// « aujourd'hui », « demain », sinon « jeu. 24 ».
    static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if days == 0 { return "aujourd'hui" }
        if days == 1 { return "demain" }
        return Formatting.formatter("EEE d", calendar: calendar).string(from: date)
    }

    /// La fonction à mettre en grand. Pendant une session : sa fin. Sinon, parmi les favoris : le cours qui approche,
    /// les heures du contrat, la paie, puis le premier favori qui a une valeur. Nil si aucun favori n'a rien à dire.
    static func featured(pinned: [String], values: [String: OutilsValue], isRunning: Bool, nextClass: Date?, now: Date) -> String? {
        if isRunning, values["end_of_day_countdown"] != nil { return "end_of_day_countdown" }
        let known: [String] = pinned.filter { values[$0] != nil }
        if let start = nextClass, known.contains("school_timetable"), start > now, start.timeIntervalSince(now) <= soonHours * 3600 {
            return "school_timetable"
        }
        for id in ["contract_hours", "pay"] where known.contains(id) { return id }
        return known.first
    }
}
