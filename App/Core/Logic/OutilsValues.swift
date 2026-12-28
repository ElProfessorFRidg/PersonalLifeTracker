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
    /// Le chiffre dans une ligne, où la légende ne se lit pas : « 19 libres ».
    var row: String? = nil

    var rowText: String { return row ?? text }
}

enum OutilsValues {
    /// Un cours est « bientôt » quand il commence dans les 14 h : ce soir pour demain matin.
    static let soonHours: Double = 14

    /// Ce qui manque à une fonction pour donner son chiffre. Nil quand rien ne manque : elle n'a juste rien à dire.
    static func missing(_ id: String, facts: AppFacts, hasRate: Bool, hasClasses: Bool, now: Date, calendar: Calendar) -> String? {
        switch id {
        case "pay": return hasRate ? nil : "Ajoute ton taux"
        case "contract_hours":
            let hours: Double = facts.weekContract(on: now, calendar: calendar)?.weeklyHours ?? 0
            return hours > 0 ? nil : "Ajoute ton contrat"
        case "school_timetable": return hasClasses ? nil : "Ajoute tes cours"
        default: return nil
        }
    }

    /// Heures du contrat cette semaine : fait sur quota. Les sessions à confirmer sont dites, jamais comptées. Nil sans contrat en cours.
    static func contractHours(facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        guard let contract = facts.weekContract(on: now, calendar: calendar), contract.weeklyHours > 0 else { return nil }
        let parts = ContractHoursInputs.split(shifts: facts.shifts, leaves: facts.leaves, contract: contract, calendar: calendar)
        let report: ContractHoursReport = ContractHoursBalance.report(
            contract: ContractHoursInputs.contract(contract, among: facts.contracts, calendar: calendar),
            sessions: ContractHoursInputs.sessions(facts.sessions, base: facts.base, now: now, calendar: calendar),
            planned: parts.planned, leave: parts.leave, today: now, rule: .unknown,
            trackedSince: FactPeriods.week(now, calendar: calendar).start, calendar: calendar)
        guard let week = report.current else { return nil }
        let waiting: String = week.pendingCount == 0 ? "" : ", \(week.pendingCount) à confirmer"
        let target: String = week.quotaMinutes > 0 ? "sur \(ContractHoursText.hours(week.quotaMinutes))" : "en congé"
        return OutilsValue(text: ContractHoursText.hours(week.doneMinutes), caption: target + waiting,
                           activity: .work, done: Double(week.doneMinutes), planned: Double(week.plannedRemainingMinutes),
                           target: week.quotaMinutes > 0 ? Double(week.quotaMinutes) : nil)
    }

    /// Net estimé du mois, même calcul que l'écran Paie. Nil sans taux ou sans heures.
    static func pay(facts: AppFacts, config: ArgentConfig, job: ArgentJob, now: Date, calendar: Calendar, money: (Double) -> String) -> OutilsValue? {
        return pay(facts: facts, jobs: [(job: job, config: config)], now: now, calendar: calendar, money: money)
    }

    /// Tous tes jobs ensemble.
    static func pay(facts: AppFacts, jobs: [(job: ArgentJob, config: ArgentConfig)], closings: [String: Int] = [:], now: Date, calendar: Calendar, money: (Double) -> String) -> OutilsValue? {
        let estimate: ArgentEstimate = jobs.filter { $0.job.hasRate }.reduce(ArgentEstimate()) {
            $0 + ArgentMonthlyPay.estimate(job: $1.job, config: $1.config, base: facts.base,
                                           interval: PayMonth.interval($1.job.employerKey, closings: closings, now: now, calendar: calendar), now: now, calendar: calendar)
        }
        if estimate.seconds == 0 { return nil }
        return OutilsValue(text: "≈ \(money(PayMath.units(fromCents: estimate.netCents)))", caption: "net ce mois", activity: .work)
    }

    /// Prochain cours : l'heure, puis le jour et la matière.
    static func nextClass(_ classes: [ClassSlot], now: Date, calendar: Calendar) -> OutilsValue? {
        guard let next = classes.first(where: { $0.start > now }) else { return nil }
        return OutilsValue(text: Formatting.clock(next.start, calendar: calendar),
                           caption: "\(day(next.start, now: now, calendar: calendar)), \(next.title)", activity: .education)
    }

    /// Aucun cours en vue parce que ce sont les vacances : le jour de la reprise. Nil hors vacances.
    static func backToSchool(_ all: [SchoolBreak], zone: SchoolZone?, now: Date, calendar: Calendar) -> OutilsValue? {
        guard let current = SchoolCalendarRules.breakCovering(now, in: all, zone: zone, calendar: calendar),
              let last = SchoolCalendarRules.parseDay(current.endDay, calendar: calendar),
              let back = calendar.date(byAdding: .day, value: 1, to: last) else { return nil }
        return OutilsValue(text: shortDay(back, calendar), caption: "fin des vacances", activity: .education)
    }

    /// Pendant des vacances, leur fin. Sinon, celles qui arrivent dans les trois mois.
    static func schoolBreak(_ all: [SchoolBreak], zone: SchoolZone?, now: Date, calendar: Calendar) -> OutilsValue? {
        if let back = backToSchool(all, zone: zone, now: now, calendar: calendar) { return back }
        guard let next = SchoolCalendarRules.nextBreak(from: now, in: all, zone: zone, calendar: calendar),
              let start = SchoolCalendarRules.parseDay(next.startDay, calendar: calendar) else { return nil }
        let days: Int = SchoolCalendarRules.daysBetween(now, start, calendar: calendar)
        return days > 0 && days <= 92 ? OutilsValue(text: inDays(days), caption: next.name, activity: .education) : nil
    }

    /// Les heures d'échange qu'on te doit, sinon celles que tu dois.
    static func swaps(_ swaps: [EchSwap]) -> OutilsValue? {
        let balance: EchBalance = EchSwapRules.balance(swaps)
        if balance.owedToMe > balance.iOwe { return OutilsValue(text: ContractHoursText.hours(balance.owedToMe - balance.iOwe), caption: "qu'on te doit", activity: .work) }
        return balance.iOwe > balance.owedToMe ? OutilsValue(text: ContractHoursText.hours(balance.iOwe - balance.owedToMe), caption: "à rendre", activity: .work) : nil
    }

    /// Le temps noté comme pas payé, tous mois confondus : il reste dû. Sinon le temps en plus du mois.
    static func extraTime(_ entries: [CTExtraEntry], now: Date, calendar: Calendar) -> OutilsValue? {
        let unpaid: Int = entries.filter { $0.paid == "no" }.reduce(0) { $0 + $1.minutes }
        if unpaid > 0 { return OutilsValue(text: ContractHoursText.hours(unpaid), caption: "pas payées", activity: .work) }
        let month: Int = CTExtraSummary.of(entries, in: FactPeriods.month(now, calendar: calendar)).total
        return month > 0 ? OutilsValue(text: ContractHoursText.hours(month), caption: "en plus ce mois-ci", activity: .work) : nil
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
        return OutilsValue(text: "\(free)", caption: "\(free > 1 ? "moments libres" : "moment libre") la semaine prochaine",
                           row: "\(free) \(free > 1 ? "libres" : "libre")")
    }

    /// Taf et cours prévus la semaine prochaine, le même total que l'écran. Nil si rien n'est planifié.
    static func nextWeekLoad(facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        let week: DateInterval = FactPeriods.week(now, calendar: calendar, offset: 1)
        let total: Int = HorLoadRules.load(shifts: facts.withoutLeaveShifts(calendar: calendar).shifts, monday: week.start, calendar: calendar).total
        if total == 0 { return nil }
        return OutilsValue(text: ContractHoursText.hours(total), caption: "la semaine prochaine", activity: .work)
    }

    /// Prochain congé posé, aujourd'hui compris.
    static func nextLeave(facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        let today: Date = calendar.startOfDay(for: now)
        guard let leave = facts.leaves.filter({ calendar.startOfDay(for: $0.endDay) >= today }).min(by: { $0.startDay < $1.startDay }) else { return nil }
        if calendar.startOfDay(for: leave.startDay) <= today { return OutilsValue(text: "En cours", caption: "congé") }
        return OutilsValue(text: shortDay(leave.startDay, calendar), caption: "prochain congé")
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

    /// Ce que tu peux dépenser par jour, sinon le jour de la paie.
    static func untilPayday(_ plan: UntilPayday.Plan?, rule: ArgentPayDayRule?, now: Date, calendar: Calendar, money: (Double) -> String) -> OutilsValue? {
        guard let plan = plan else { return payDay(rule: rule, now: now, calendar: calendar) }
        if plan.free < 0 { return OutilsValue(text: money(PayMath.units(fromCents: -plan.free)), caption: "manquent avant la paie") }
        return OutilsValue(text: money(PayMath.units(fromCents: plan.perDay)), caption: "par jour jusqu'à la paie")
    }

    /// Jours avant la fin du contrat en cours, quand elle est dans les trois mois.
    static func contractEnd(facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        let today: Date = calendar.startOfDay(for: now)
        guard let end = facts.job(on: now, calendar: calendar)?.end,
              let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: end)).day, (0...90).contains(days) else { return nil }
        return OutilsValue(text: inDays(days), caption: "fin de contrat", activity: .work)
    }

    /// Taf fait et encore prévu ce mois. Nil si plus rien n'est prévu : le total est déjà ailleurs.
    static func monthEnd(facts: AppFacts, closings: [String: Int] = [:], now: Date, calendar: Calendar) -> OutilsValue? {
        let key: String = facts.contract(on: now, calendar: calendar)?.employerID?.uuidString ?? "none"
        let month: DateInterval = PayMonth.interval(key, closings: closings, now: now, calendar: calendar)
        let left: Int = facts.shifts.filter { (s: ShiftFact) -> Bool in
            s.activity == .work && s.end > now && s.start < month.end && !PlanningWeekRules.isOnLeave(s, leaves: facts.leaves, calendar: calendar)
        }.reduce(0) { $0 + $1.minutesLeft(now) }
        if left == 0 { return nil }
        return OutilsValue(text: "encore \(ContractHoursText.hours(left))", caption: "prévues ce mois", activity: .work)
    }

    /// Prochain férié où tu travailles, dans le mois qui vient.
    static func workedHoliday(facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        let end: Date = calendar.date(byAdding: .day, value: 31, to: now) ?? now
        guard let shift = facts.shifts.first(where: { (s: ShiftFact) -> Bool in
            s.activity == .work && s.start > now && s.start < end && SchoolCalendarRules.isPublicHoliday(s.start, calendar: calendar)
                && !PlanningWeekRules.isOnLeave(s, leaves: facts.leaves, calendar: calendar)
        }) else { return nil }
        return OutilsValue(text: shortDay(shift.start, calendar), caption: "férié au taf", activity: .work)
    }

    /// Jours avant le premier examen.
    static func exam(_ start: Date?, now: Date, calendar: Calendar) -> OutilsValue? {
        guard let start = start, let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: start)).day,
              (0...90).contains(days) else { return nil }
        return OutilsValue(text: inDays(days), caption: "avant l'examen", activity: .education)
    }

    static func parcoursup(now: Date, calendar: Calendar) -> OutilsValue? {
        return Parcoursup.next(now: now, calendar: calendar).map { (step: ParcoursupStep) in
            OutilsValue(text: inDays(Parcoursup.days(to: step, now: now, calendar: calendar)), caption: step.countdown, activity: .education)
        }
    }

    static func jobHunt(_ data: JobHuntData) -> OutilsValue? {
        let waiting: Int = data.applications.filter { JobHunt.isWaiting($0) }.count
        return waiting == 0 ? nil : OutilsValue(text: "\(waiting)", caption: "en attente", activity: .work)
    }

    /// Ce qui reste à rendre, et le plus pressé.
    static func homework(_ data: HomeworkData, now: Date, calendar: Calendar) -> OutilsValue? {
        let open: [Homework] = Homeworks.open(data)
        return open.first.map { OutilsValue(text: Homeworks.count(open.count), caption: "\(Homeworks.dueText($0.due, now: now, calendar: calendar)), \($0.subject.isEmpty ? $0.text : $0.subject)", activity: .education) }
    }

    static func flashcards(_ data: FlashcardData, now: Date, calendar: Calendar) -> OutilsValue? {
        let waiting: Int = Flashcards.waiting(data.cards, now: now, calendar: calendar).count
        return waiting == 0 ? nil : OutilsValue(text: Flashcards.count(waiting), caption: "à revoir, \(Flashcards.minutes(waiting)) min", activity: .education)
    }

    static func groceries(_ data: GroceryData) -> OutilsValue? {
        let left: Int = Groceries.left(data).count
        return left == 0 ? nil : OutilsValue(text: Groceries.count(left), caption: "à prendre", activity: .shopping)
    }

    static func tillCodes(_ data: TillCodesData) -> OutilsValue? {
        let left: Int = TillCodes.unknown(data.codes).count
        if data.codes.isEmpty { return nil }
        return OutilsValue(text: TillCodes.count(data.codes.count), caption: left == 0 ? "tous sus" : "\(left) à apprendre", activity: .work)
    }

    /// Au magasin, celle d'ici.
    static func cards(_ data: WalletCardsData, facts: AppFacts) -> OutilsValue? {
        if let card = WalletCards.here(data, facts: facts) { return OutilsValue(text: card.name, caption: "prête à scanner", activity: .shopping) }
        return data.cards.isEmpty ? nil : OutilsValue(text: "\(data.cards.count)", caption: data.cards.count > 1 ? "cartes rangées" : "carte rangée", activity: nil)
    }

    static func bigDay(_ data: BigDaysData, now: Date, calendar: Calendar) -> OutilsValue? {
        return BigDays.next(data, now: now, calendar: calendar).map { OutilsValue(text: inDays(BigDays.daysLeft($0, now: now, calendar: calendar)), caption: $0.name, activity: nil) }
    }

    /// Un essai qui finit d'abord, sinon combien t'en as. Pas de montant.
    static func subscriptions(_ data: SubscriptionsData, now: Date, calendar: Calendar) -> OutilsValue? {
        let list: [Subscription] = Subscriptions.open(data)
        let trials: [(item: Subscription, left: Int)] = list.filter { Subscriptions.isFree($0, now: now, calendar: calendar) }.compactMap { (item: Subscription) in Subscriptions.daysLeft(item, now: now, calendar: calendar).map { (item, $0) } }
        if let trial = trials.min(by: { $0.left < $1.left }) { return OutilsValue(text: inDays(trial.left), caption: "\(trial.item.name) devient payant", activity: nil) }
        return list.isEmpty ? nil : OutilsValue(text: "\(list.count)", caption: list.count > 1 ? "abonnements" : "abonnement", activity: nil)
    }

    /// Des noms, pas de montant.
    static func debts(_ data: DebtsData) -> OutilsValue? {
        let people: [Debts.Person] = Debts.people(data)
        let owed: [Debts.Person] = people.filter { $0.isOwed }
        if owed.count > 1 { return OutilsValue(text: "\(owed.count)", caption: "te doivent des sous", activity: nil) }
        if let one = owed.first { return OutilsValue(text: one.name, caption: "te doit des sous", activity: nil) }
        return people.first.map { OutilsValue(text: $0.name, caption: "attend ses sous", activity: nil) }
    }

    static func grades(_ data: GradesData) -> OutilsValue? {
        return Grades.overall(Grades.current(data), weights: data.weights).map { OutilsValue(text: Grades.text($0), caption: "de moyenne", activity: nil) }
    }

    /// Ce qui presse, sinon tout ce qui attend.
    static func todos(_ data: TodosData, now: Date, calendar: Calendar) -> OutilsValue? {
        let today: Date = calendar.startOfDay(for: now)
        let list: [Todo] = Todos.open(data)
        let due: Int = list.filter { ($0.day ?? .distantFuture) <= today }.count
        if due > 0 { return OutilsValue(text: "\(due)", caption: "aujourd'hui", activity: nil) }
        return list.isEmpty ? nil : OutilsValue(text: "\(list.count)", caption: "à faire", activity: nil)
    }

    /// Le prochain rendez-vous.
    static func appointment(_ shifts: [ShiftFact], now: Date, calendar: Calendar) -> OutilsValue? {
        return Appointments.upcoming(shifts, now: now).first.map { OutilsValue(text: inDays(Appointments.daysLeft($0.start, now: now, calendar: calendar)), caption: $0.note, activity: nil) }
    }

    /// La prochaine leçon, sinon les heures faites.
    static func driving(_ data: DrivingData, now: Date, calendar: Calendar) -> OutilsValue? {
        if let lesson = Driving.upcoming(data, now: now).first {
            let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: lesson.start)).day ?? 0
            return OutilsValue(text: inDays(days), caption: "conduite à \(Formatting.clock(lesson.start, calendar: calendar))", activity: nil)
        }
        let done: Int = Driving.doneMinutes(data, now: now)
        return done > 0 ? OutilsValue(text: Formatting.duration(minutes: done), caption: "sur \(Driving.goalMinutes(data) / 60) h", activity: nil) : nil
    }

    /// La moyenne des notes déjà tapées.
    static func bac(_ grades: BacGrades) -> OutilsValue? {
        let result: BacRules.Result = BacRules.result(BacRules.lines(grades, track: grades.track ?? .general), notes: grades.notes, target: grades.target)
        return result.average.map { OutilsValue(text: BacRules.text($0), caption: "de moyenne", activity: .education) }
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

    /// Jours travaillés d'affilée, prévu compris. Nil sous deux jours : ça ne dit rien.
    static func daysInARow(facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        let days: Set<Date> = ContratWork.workedDays(ContratWork.spans(facts: facts, now: now, calendar: calendar), calendar: calendar)
        let streak: Int = ContratWork.streak(around: now, days: days, calendar: calendar)
        return streak < 2 ? nil : OutilsValue(text: "\(streak) jours", caption: "d'affilée", activity: .work)
    }

    /// Prochaine sonnerie : l'heure, puis le jour.
    static func wake(_ date: Date?, now: Date, calendar: Calendar) -> OutilsValue? {
        guard let date = date, date > now else { return nil }
        return OutilsValue(text: Formatting.clock(date, calendar: calendar), caption: day(date, now: now, calendar: calendar))
    }

    /// Part déjà mise de côté, tous objectifs ensemble.
    static func savings(_ goals: [ArgentGoal]) -> OutilsValue? {
        let target: Int = goals.reduce(0) { $0 + $1.targetCents }
        if target <= 0 { return nil }
        let saved: Int = goals.reduce(0) { $0 + min($1.savedCents, $1.targetCents) }
        return OutilsValue(text: "\(saved * 100 / target)\u{00A0}%", caption: "mis de côté", done: Double(saved), target: Double(target))
    }

    /// Ce mois-ci, sinon celui d'avant : le 1er, la tuile ne se vide pas.
    static func tips(_ all: [Tip], now: Date, calendar: Calendar, money: (Double) -> String) -> OutilsValue? {
        for (offset, name) in [(0, "de pourboires ce mois"), (-1, "de pourboires le mois dernier")] {
            let cents: Int = Tips.total(all, in: FactPeriods.month(now, calendar: calendar, offset: offset))
            if cents > 0 { return OutilsValue(text: money(PayMath.units(fromCents: cents)), caption: name) }
        }
        return nil
    }

    /// La lettre de cette semaine. Nil quand toutes les semaines se ressemblent.
    static func rotation(facts: AppFacts, saved: HorRotation, now: Date, calendar: Calendar) -> OutilsValue? {
        let known: [ShiftFact] = LivedShifts.habits(facts, now: now, calendar: calendar)
        guard let cycle = PlanningCycle.of(shifts: known, leaves: facts.leaves, saved: saved, now: now, calendar: calendar),
              let letter = cycle.letter(PlanningRules.weekStart(for: now, calendar: calendar), calendar: calendar) else { return nil }
        return OutilsValue(text: letter, caption: "cette semaine", activity: .work)
    }

    /// Les trajets du mois, remboursement déduit : le chiffre de l'écran.
    static func travel(_ data: ArgentTravelData, facts: AppFacts, now: Date, calendar: Calendar, money: (Double) -> String) -> OutilsValue? {
        let month: DateInterval = FactPeriods.month(now, calendar: calendar)
        let days: Int = ArgentTravel.workDays(ArgentJob.from(facts: facts, now: now, calendar: calendar).sessions, in: month, calendar: calendar)
        guard let cents = ArgentTravel.monthlyCents(data, days: days), cents > 0 else { return nil }
        return OutilsValue(text: money(PayMath.units(fromCents: cents)), caption: "de trajets ce mois")
    }

    /// À ta charge ce mois-ci. Nil sans frais noté.
    static func expenses(_ all: [ArgentExpense], now: Date, calendar: Calendar, money: (Double) -> String) -> OutilsValue? {
        let own: Int = ArgentExpenses.ownCents(all, in: FactPeriods.month(now, calendar: calendar))
        return own == 0 ? nil : OutilsValue(text: money(PayMath.units(fromCents: own)), caption: "de frais ce mois")
    }

    /// Tout le taf confirmé et fini, pour le CV.
    static func experience(facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        let minutes: Int = ContratWork.workSessions(facts).filter { $0.isConfirmed && $0.end != nil }
            .reduce(0) { $0 + $1.countedMinutes(base: facts.base, now: now, calendar: calendar) }
        return minutes < 60 ? nil : OutilsValue(text: "\(minutes / 60)\u{00A0}h", caption: "de taf en tout", activity: .work)
    }

    /// Résolutions encore debout.
    static func resolutions(_ data: ResolutionsData, facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        if data.items.isEmpty { return nil }
        let past: Resolutions.Past = Resolutions.Past(facts: facts, now: now, calendar: calendar)
        let held: Int = Resolutions.standing(data, past: past, now: now, calendar: calendar)
        return OutilsValue(text: "\(held) sur \(data.items.count)", caption: held > 1 ? "tenues" : "tenue", done: Double(held), target: Double(data.items.count))
    }

    /// Trophées gagnés sur tous ceux qui existent.
    static func trophees(_ all: [Trophee]) -> OutilsValue? {
        let won: Int = all.filter { $0.level > 0 }.count
        return won == 0 ? nil : OutilsValue(text: "\(won) sur \(all.count)", caption: "gagnés", done: Double(won), target: Double(all.count))
    }

    /// Fiabilité de la semaine, en pourcentage.
    static func trust(facts: AppFacts, now: Date, calendar: Calendar) -> OutilsValue? {
        guard let report = DataTrustRules.period(FactPeriods.week(now, calendar: calendar), facts: facts, now: now, calendar: calendar) else { return nil }
        return OutilsValue(text: "\(report.score)\u{00A0}%", caption: "cette semaine", done: Double(report.score), target: 100)
    }

    /// « 1er mars ».
    private static func shortDay(_ date: Date, _ calendar: Calendar) -> String { return DonneesText.ordinal(Formatting.formatter("d MMM", calendar: calendar).string(from: date)) }

    /// « aujourd'hui », « demain », sinon « jeu. 24 ».
    static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if days == 0 { return "aujourd'hui" }
        if days == 1 { return "demain" }
        return Formatting.formatter("EEE d", calendar: calendar).string(from: date)
    }

    /// La fonction à mettre en grand. Pendant une session : sa fin. Sinon, parmi les favoris : le cours qui approche,
    /// les heures du contrat, la paie, puis le premier favori qui a une valeur. Nil si aucun favori n'a rien à dire,
    /// ou si tout est vide (`isNew`) : une date de vacances en grand ne parle pas de toi.
    static func featured(pinned: [String], values: [String: OutilsValue], isRunning: Bool, nextClass: Date?, isNew: Bool = false, now: Date) -> String? {
        if isNew { return nil }
        if isRunning, values["end_of_day_countdown"] != nil { return "end_of_day_countdown" }
        let known: [String] = pinned.filter { values[$0] != nil }
        if let start = nextClass, known.contains("school_timetable"), start > now, start.timeIntervalSince(now) <= soonHours * 3600 {
            return "school_timetable"
        }
        for id in ["contract_hours", "pay"] where known.contains(id) { return id }
        return known.first
    }
}
