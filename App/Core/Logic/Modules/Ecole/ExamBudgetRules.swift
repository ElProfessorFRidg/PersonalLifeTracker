import Foundation

/// Réglages du budget d'heures de travail à l'approche des épreuves. Valeurs par défaut : choix de l'app.
struct ExamBudgetSettings: Codable, Equatable {
    var revisionMinutesPerWeek: Int = 10 * 60
    var sleepMinutesPerNight: Int = 8 * 60
    /// Repas, douche, temps à toi.
    var lifeMinutesPerDay: Int = 4 * 60
    /// Aller et retour d'une journée de cours.
    var travelMinutesPerClassDay: Int = 40
}

struct ExamBudget: Equatable {
    let classMinutes: Int
    let travelMinutes: Int
    let revisionMinutes: Int
    let restMinutes: Int
    /// Ce qui reste pour travailler sur la semaine, jamais négatif.
    let workMinutes: Int
}

/// Règles pures du mode « bac en approche » (section 100).
enum ExamBudgetRules {
    static let approachDays: Int = 30
    static let weekMinutes: Int = 7 * 24 * 60

    static func isApproaching(_ period: ExamPeriod?, now: Date, calendar: Calendar) -> Bool {
        guard let period = period else { return false }
        switch ExamModeRules.phase(of: period, now: now, calendar: calendar) {
        case .active: return true
        case .upcoming(let days): return days <= approachDays
        case .over: return false
        }
    }

    /// Heures de la semaine moins cours, trajets, révision et repos (sommeil et vie quotidienne).
    static func budget(classMinutes: Int, classDays: Int, settings: ExamBudgetSettings) -> ExamBudget {
        let travel: Int = max(0, classDays) * max(0, settings.travelMinutesPerClassDay)
        let rest: Int = 7 * (max(0, settings.sleepMinutesPerNight) + max(0, settings.lifeMinutesPerDay))
        let revision: Int = max(0, settings.revisionMinutesPerWeek)
        let left: Int = weekMinutes - max(0, classMinutes) - travel - revision - rest
        return ExamBudget(classMinutes: max(0, classMinutes), travelMinutes: travel, revisionMinutes: revision,
                          restMinutes: rest, workMinutes: max(0, left))
    }

    /// Temps de travail qui tient encore d'ici la fin de la semaine : ce qui reste de temps, moins le repos, les cours, la révision
    /// et le taf déjà prévu. `plannedMinutes` : taf pas encore commencé.
    static func room(classes: [ClassSlot], revisionDone: Int, plannedMinutes: Int, settings: ExamBudgetSettings, week: DateInterval,
                     now: Date, calendar: Calendar) -> Int {
        let time: Int = max(0, Int(week.end.timeIntervalSince(max(now, week.start))) / 60)
        let coming = classLoad(classes.filter { $0.start >= now }, week: week, calendar: calendar)
        let rest: Int = (max(0, settings.sleepMinutesPerNight) + max(0, settings.lifeMinutesPerDay)) * time / (24 * 60)
        let revision: Int = max(0, settings.revisionMinutesPerWeek - revisionDone)
        return max(0, time - rest - coming.minutes - coming.days * max(0, settings.travelMinutesPerClassDay) - revision - plannedMinutes)
    }

    /// Encore possible (positif) ou de trop (négatif). Le dimanche soir, une semaine presque vide ne laisse plus 30 h.
    static func left(budget: ExamBudget, workMinutes: Int, room: Int) -> Int {
        let left: Int = budget.workMinutes - workMinutes
        return left <= 0 ? left : min(left, room)
    }

    /// Travail de la semaine : ce qui est fait, confirmé ou pas encore, plus ce qui est prévu et pas encore commencé.
    static func workMinutes(facts: AppFacts, week: DateInterval, now: Date, calendar: Calendar) -> Int {
        let planned: Int = facts.withoutLeaveShifts(calendar: calendar).shifts
            .filter { $0.activity == .work && $0.start > now && $0.start >= week.start && $0.start < week.end }
            .reduce(0) { (sum: Int, s: ShiftFact) -> Int in return sum + s.minutes }
        return doneMinutes(facts: facts, week: week, now: now, calendar: calendar) + planned
    }

    static func doneMinutes(facts: AppFacts, week: DateInterval, now: Date, calendar: Calendar) -> Int {
        return facts.minutes(in: week, activity: .work, now: now, calendar: calendar)
            + facts.minutes(in: week, activity: .work, waiting: true, now: now, calendar: calendar)
    }

    /// Minutes de cours et nombre de jours de cours (les créneaux qui se chevauchent comptent une fois).
    static func classLoad(_ classes: [ClassSlot], week: DateInterval, calendar: Calendar) -> (minutes: Int, days: Int) {
        let inside: [StudyBusy] = classes
            .filter { $0.start >= week.start && $0.start < week.end }
            .map { StudyBusy(start: $0.start, end: $0.end) }
        let merged: [StudyBusy] = StudySlotsRules.merged(inside)
        let minutes: Int = merged.reduce(0) { (sum: Int, b: StudyBusy) -> Int in
            return sum + Int(b.end.timeIntervalSince(b.start)) / 60
        }
        let days: Set<Date> = Set(merged.map { calendar.startOfDay(for: $0.start) })
        return (minutes, days.count)
    }

    /// Révision faite dans la semaine : sessions perso dont la note parle de révision.
    static func revisionDoneMinutes(facts: AppFacts, week: DateInterval, now: Date, calendar: Calendar) -> Int {
        return facts.sessions
            .filter { $0.activity == .personal && $0.start >= week.start && $0.start < week.end }
            .filter { $0.note.range(of: "revision", options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            .reduce(0) { (sum: Int, s: SessionFact) -> Int in
                return sum + s.countedMinutes(base: .exact, now: now, calendar: calendar)
            }
    }

    /// Brouillon à envoyer soi-même. Aucun argument juridique.
    static func draft(budgetMinutes: Int) -> String {
        return "Bonjour, mes épreuves approchent. Est-ce qu'on pourrait aménager mes horaires sur cette période, "
            + "autour de \(Formatting.duration(minutes: budgetMinutes)) par semaine ? Merci beaucoup."
    }
}
