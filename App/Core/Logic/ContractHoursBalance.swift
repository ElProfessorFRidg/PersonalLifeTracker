import Foundation

// Équilibrage des heures du contrat (module contract_hours). Logique pure : Foundation seulement.
// Spec section 106 (équilibrage, compteurs, projection, suggestions) et section 109 (alerte de proximité du quota).
// L'app informe, elle ne dit jamais un droit : classement des heures et repos compensateur restent "à vérifier".

// MARK: - Entrées

/// Une session vue par le calcul. `minutes` est la durée retenue selon la base de calcul (section 13.1),
/// nil si une borne est en zone de doute sans choix (la session est alors "à confirmer", jamais comptée).
struct HoursSessionInput: Equatable {
    let start: Date
    /// nil = session en cours (la fin vaut `today`).
    let end: Date?
    let minutes: Int?
    /// La même durée à la seconde : vingt sessions n'additionnent pas vingt arrondis.
    let seconds: Int?
    let isConfirmed: Bool
    /// Les heures retenues, quand elles ne sont pas les exactes : dix minutes après minuit arrondies à minuit restent au dimanche.
    let kept: DateInterval?

    init(start: Date, end: Date?, minutes: Int?, seconds: Int? = nil, isConfirmed: Bool = true, kept: DateInterval? = nil) {
        self.start = start
        self.end = end
        self.minutes = minutes
        self.seconds = seconds ?? minutes.map { $0 * 60 }
        self.isConfirmed = isConfirmed
        self.kept = kept
    }
}

/// Un créneau planifié (106.2).
struct HoursPlannedShift: Equatable {
    let start: Date
    let end: Date
}

/// Congés et maladie vus par le calcul : les jours posés, et les créneaux qui étaient prévus ces jours-là.
struct HoursLeave: Equatable {
    var days: [DateInterval] = []
    var shifts: [HoursPlannedShift] = []
}

/// Le contrat vu par le calcul : minutes par semaine (13 h = 780) et dates (la date de fin est incluse).
struct HoursContractInput: Equatable {
    let weeklyMinutes: Int
    let start: Date
    let end: Date?
    /// Un job renouvelé ou changé par avenant : chaque semaine garde les heures de son contrat à elle. Du plus ancien au plus récent.
    var steps: [HoursStep] = []

    /// Les heures attendues ce jour-là.
    func minutes(on day: Date) -> Int {
        return steps.last(where: { $0.start <= day })?.weeklyMinutes ?? steps.first?.weeklyMinutes ?? weeklyMinutes
    }
}

struct HoursStep: Equatable {
    let start: Date
    let weeklyMinutes: Int
}

/// 106.4 : ce qui se passe réellement pour l'utilisateur. Par défaut l'app ne présume rien.
enum HoursCarryRule: String, CaseIterable {
    case unknown
    case carried
    case smoothedMonth
    case paid
    case notCarried

    var title: String {
        switch self {
        case .unknown: return "À renseigner"
        case .carried: return "Reporté sur la période suivante"
        case .smoothedMonth: return "Lissé sur le mois"
        case .paid: return "Payé en heures en plus"
        case .notCarried: return "Non reporté"
        }
    }

    var detail: String {
        switch self {
        case .unknown: return "Je ne sais pas encore, je compte sans reporter."
        case .carried: return "Le trop et le manque passent d'une semaine à l'autre."
        case .smoothedMonth: return "Le trop et le manque se compensent dans le même mois."
        case .paid: return "Le trop est payé en plus, il ne reste rien d'avance."
        case .notCarried: return "Chaque semaine repart de zéro."
        }
    }
}

// MARK: - Sorties

enum WeekStatus: Equatable {
    case inContract
    case under
    case over
    /// Semaine en cours, rien de prévu : pas encore un manque.
    case inProgress
    /// Une session de la semaine attend une confirmation : le total n'est pas définitif.
    case toConfirm
    /// Moins d'heures à cause d'un congé, ou d'un contrat qui commence ou finit dans la semaine : pas un manque.
    case excused
}

struct WeekBalance: Equatable {
    /// Lundi 00:00 (calendrier explicite).
    let weekStart: Date
    /// Lundi suivant 00:00, exclu. Une semaine de changement d'heure fait 167 h ou 169 h.
    let weekEnd: Date
    let isoYear: Int
    let isoWeek: Int
    /// Année et mois du jeudi de la semaine (202611 pour novembre 2026) : le mois ISO d'une semaine à cheval.
    let monthKey: Int
    /// Heures du contrat, moins les créneaux qui tombaient sur un congé. Jamais réduites au nombre de jours :
    /// 13 h se font en deux ou trois jours, pas un peu chaque jour.
    let quotaMinutes: Int
    /// Le contrat commence ou finit dans la semaine.
    let isPartial: Bool
    /// Jours posés sans aucune heure faite, et les heures prévues ces jours-là.
    let leaveDays: Int
    let leaveMinutes: Int
    let doneMinutes: Int
    /// Créneaux planifiés encore à venir (à partir de maintenant), 0 pour une semaine finie.
    let plannedRemainingMinutes: Int
    let projectedMinutes: Int
    /// Sessions de la semaine à confirmer (exclues du total).
    let pendingCount: Int
    let isCurrent: Bool
    let isComplete: Bool
    /// Jours du contrat encore devant toi dans la semaine, aujourd'hui compris.
    let remainingDays: Int
    let status: WeekStatus
    /// Lundi à dimanche.
    let dayDone: [Int]
    let dayPlanned: [Int]

    /// Projection moins quota. Pour une semaine finie, c'est le réalisé moins le quota.
    var deltaMinutes: Int { return projectedMinutes - quotaMinutes }

    /// Semaine finie sans aucune heure : rien n'a été noté, ça ne veut pas dire que tu dois ces heures.
    var isUntracked: Bool { return isComplete && doneMinutes == 0 && pendingCount == 0 }
    /// Il manque des heures, mais on ne sait pas combien étaient attendues : congé sans créneau prévu, ou semaine coupée par le contrat.
    var isLackExcused: Bool { return projectedMinutes < quotaMinutes && (isPartial || (leaveDays > 0 && leaveMinutes == 0)) }
    /// Le quota n'a de sens que sur une semaine suivie. Coupée par le contrat, elle compte dès que ses heures y sont : seul le manque
    /// reste inconnu.
    var isComparable: Bool { return !isUntracked && pendingCount == 0 && !isLackExcused }
}

/// 106.4 : compteurs. Le repos compensateur n'est pas calculé : il dépend de la convention (pack absent), "à renseigner".
struct HoursCounters: Equatable {
    let rule: HoursCarryRule
    let advanceMinutes: Int
    let catchUpMinutes: Int
    /// Heures en plus qui seraient payées (règle "payé en heures en plus"), sur le mois.
    let paidExtraMinutes: Int
    /// Semaines finies prises en compte, et semaines laissées de côté car des sessions sont à confirmer.
    let weeksCounted: Int
    let weeksSkippedPending: Int
}

/// 106.6 : distribution réelle sur les dernières semaines pleines et finies.
struct HoursDistribution: Equatable {
    let weeksCount: Int
    let averageMinutes: Int
    let minMinutes: Int
    let maxMinutes: Int
    let overCount: Int
    /// Dépassement fréquent (au moins la moitié des semaines, sur 4 semaines ou plus) : signalé doucement.
    let recurrentOver: Bool
    /// Faux quand un avenant a changé les heures en route : « tes 13 h » ne vaut plus pour toutes ces semaines.
    var isSameQuota: Bool = true
}

enum ContractPeriodState: Equatable {
    case notStarted
    case running
    case ended
}

struct ContractHoursReport: Equatable {
    let state: ContractPeriodState
    /// De la première semaine du contrat à la semaine courante (ou la dernière du contrat), dans l'ordre.
    let weeks: [WeekBalance]
    let current: WeekBalance?
    let counters: HoursCounters
    let distribution: HoursDistribution?
    /// Ce que tu fais d'habitude un jour où tu bosses. Nil sans assez de jours notés.
    var usualDayMinutes: Int? = nil
}

/// Heures du contrat à afficher pour une semaine regardée seule.
struct HoursWeekTarget: Equatable {
    let minutes: Int
    let isLackExcused: Bool
}

/// 109 : niveau d'alerte de proximité d'une limite.
enum QuotaAlertLevel: Equatable {
    case off
    /// Il reste `remainingMinutes` (>0) et un seuil activé est franchi.
    case remaining(minutes: Int)
    case reached
    case exceeded(overMinutes: Int)
}

/// 106.3 et 106.7 : ce que l'app propose, toujours sans décider à ta place.
enum HoursSuggestion: Equatable {
    case nothingToChange
    /// Au-dessus du contrat : classement à vérifier (106.5).
    case explainOver(minutes: Int)
    /// Il manque `minutes`, et il reste `days` jours pour les faire.
    case placeMissing(minutes: Int, days: Int)
}

// MARK: - Calcul

enum ContractHoursBalance {

    // MARK: Semaines (ISO 8601, lundi)

    /// Lundi 00:00 de la semaine qui contient `date`. Indépendant du réglage `firstWeekday` du calendrier.
    static func weekStart(of date: Date, calendar: Calendar) -> Date {
        let day: Date = calendar.startOfDay(for: date)
        let weekday: Int = calendar.component(.weekday, from: day)
        let offset: Int = (weekday + 5) % 7
        return addDays(-offset, to: day, calendar: calendar)
    }

    /// Année et numéro ISO de la semaine : celle du jeudi (la semaine du 28 déc. 2026 est la 53 de 2026,
    /// celle du 4 janv. 2027 est la 1 de 2027).
    static func isoWeek(weekStart: Date, calendar: Calendar) -> (year: Int, week: Int) {
        let thursday: Date = addDays(3, to: weekStart, calendar: calendar)
        let year: Int = calendar.component(.year, from: thursday)
        let ordinal: Int = calendar.ordinality(of: .day, in: .year, for: thursday) ?? 1
        return (year, (ordinal - 1) / 7 + 1)
    }

    static func monthKey(weekStart: Date, calendar: Calendar) -> Int {
        let thursday: Date = addDays(3, to: weekStart, calendar: calendar)
        let year: Int = calendar.component(.year, from: thursday)
        let month: Int = calendar.component(.month, from: thursday)
        return year * 100 + month
    }

    static func addDays(_ n: Int, to date: Date, calendar: Calendar) -> Date {
        return calendar.date(byAdding: .day, value: n, to: date) ?? date.addingTimeInterval(Double(n) * 86400)
    }

    // MARK: Découpe d'une durée sur des bornes

    private static func overlaps(start: Date, end: Date, from: Date, to: Date) -> Bool {
        if end > start {
            return end > from && start < to
        }
        return start >= from && start < to
    }

    /// Part de `minutes` (durée retenue de la session, en minutes ou en secondes) qui tombe dans [from, to[, répartie au prorata du temps réel.
    /// Les parts d'une session découpée en plusieurs intervalles consécutifs s'additionnent exactement à `minutes`.
    static func share(minutes: Int, start: Date, end: Date, from: Date, to: Date) -> Int {
        let total: Double = end.timeIntervalSince(start)
        if total <= 0 {
            return (start >= from && start < to) ? minutes : 0
        }
        let a: Date = min(max(from, start), end)
        let b: Date = min(max(to, start), end)
        let cumA: Int = Int((Double(minutes) * a.timeIntervalSince(start) / total).rounded())
        let cumB: Int = Int((Double(minutes) * b.timeIntervalSince(start) / total).rounded())
        return cumB - cumA
    }

    private static func overlapMinutes(_ s: Date, _ e: Date, _ from: Date, _ to: Date) -> Int {
        let a: Date = max(s, from)
        let b: Date = min(e, to)
        if b > a {
            return Int(b.timeIntervalSince(a) / 60)
        }
        return 0
    }

    // MARK: Rapport

    /// Rapport complet du contrat à la date `today`.
    /// Une semaine coupée par le contrat garde le quota entier : personne ne sait sur quels jours les heures tombaient.
    /// Ce qui manque cette semaine-là, ou pendant un congé, n'est jamais compté comme dû.
    /// `trackedSince` : première session connue. Les semaines d'avant n'ont pas été suivies, elles ne sont pas des heures à rattraper.
    static func report(contract: HoursContractInput,
                       sessions: [HoursSessionInput],
                       planned: [HoursPlannedShift],
                       leave: HoursLeave = HoursLeave(),
                       today: Date,
                       rule: HoursCarryRule,
                       trackedSince: Date? = nil,
                       calendar: Calendar) -> ContractHoursReport {
        let firstDay: Date = calendar.startOfDay(for: contract.start)
        var lastDay: Date? = nil
        if let e = contract.end {
            lastDay = calendar.startOfDay(for: e)
        }
        let todayStart: Date = calendar.startOfDay(for: today)

        if todayStart < firstDay {
            return ContractHoursReport(state: .notStarted, weeks: [], current: nil,
                                       counters: emptyCounters(rule), distribution: nil)
        }

        var state: ContractPeriodState = .running
        var reference: Date = todayStart
        if let last = lastDay, last < todayStart {
            state = .ended
            reference = last
        }

        let lastWeek: Date = weekStart(of: reference, calendar: calendar)
        var firstWeek: Date = weekStart(of: firstDay, calendar: calendar)
        if let tracked = trackedSince {
            firstWeek = max(firstWeek, min(weekStart(of: tracked, calendar: calendar), lastWeek))
        }
        var weeks: [WeekBalance] = []
        var ws: Date = firstWeek
        var guardCount: Int = 0
        while ws <= lastWeek && guardCount < 600 {
            let w: WeekBalance = makeWeek(weekStart: ws, firstDay: firstDay, lastDay: lastDay,
                                          weeklyMinutes: contract.minutes(on: ws <= todayStart && addDays(7, to: ws, calendar: calendar) > today ? todayStart : ws),
                                          hasNewHours: contract.minutes(on: ws) != contract.minutes(on: addDays(6, to: ws, calendar: calendar)),
                                          sessions: sessions, planned: planned, leave: leave,
                                          today: today, todayStart: todayStart, calendar: calendar)
            weeks.append(w)
            ws = addDays(7, to: ws, calendar: calendar)
            guardCount += 1
        }

        var current: WeekBalance? = nil
        if let lastWeekBalance = weeks.last, lastWeekBalance.isCurrent {
            current = lastWeekBalance
        }
        return ContractHoursReport(state: state,
                                   weeks: weeks,
                                   current: current,
                                   counters: counters(weeks: weeks, rule: rule),
                                   distribution: distribution(weeks: weeks),
                                   usualDayMinutes: usualDayMinutes(weeks: weeks))
    }

    /// Durée du milieu des jours travaillés, sur les huit dernières semaines finies. Trois jours notés au moins.
    static func usualDayMinutes(weeks: [WeekBalance]) -> Int? {
        let days: [Int] = weeks.filter { $0.isComplete && $0.pendingCount == 0 }.suffix(8).flatMap { $0.dayDone }.filter { $0 > 0 }.sorted()
        return days.count < 3 ? nil : days[days.count / 2]
    }

    /// Heures du contrat pour une semaine regardée seule (Stats). Nil quand il n'y a rien à comparer : semaine finie vide, heures
    /// qui manquent à cause d'un congé ou du contrat qui commence ou finit là, et semaine entière de congé. Même règle que Mon contrat.
    static func target(contract: HoursContractInput, week: DateInterval, sessions: [HoursSessionInput], leave: HoursLeave = HoursLeave(),
                       now: Date, calendar: Calendar) -> HoursWeekTarget? {
        let isFinished: Bool = week.end <= now
        // Les semaines d'avant ne changent rien à celle-ci : inutile de refaire tout le contrat.
        let found: ContractHoursReport = report(contract: contract, sessions: sessions, planned: [], leave: leave, today: isFinished ? week.end : max(now, week.start),
                                                rule: .unknown, trackedSince: week.start, calendar: calendar)
        let monday: Date = weekStart(of: week.start, calendar: calendar)
        guard let balance = found.weeks.first(where: { $0.weekStart == monday }), balance.quotaMinutes > 0 else { return nil }
        if isFinished && !balance.isComparable { return nil }
        return HoursWeekTarget(minutes: balance.quotaMinutes, isLackExcused: balance.isLackExcused)
    }

    private static func emptyCounters(_ rule: HoursCarryRule) -> HoursCounters {
        return HoursCounters(rule: rule, advanceMinutes: 0, catchUpMinutes: 0, paidExtraMinutes: 0,
                             weeksCounted: 0, weeksSkippedPending: 0)
    }

    private static func makeWeek(weekStart ws: Date,
                                 firstDay: Date,
                                 lastDay: Date?,
                                 weeklyMinutes: Int,
                                 hasNewHours: Bool,
                                 sessions: [HoursSessionInput],
                                 planned: [HoursPlannedShift],
                                 leave: HoursLeave,
                                 today: Date,
                                 todayStart: Date,
                                 calendar: Calendar) -> WeekBalance {
        var bounds: [Date] = []
        for i in 0...7 {
            bounds.append(addDays(i, to: ws, calendar: calendar))
        }
        let weekEnd: Date = bounds[7]
        let isComplete: Bool = weekEnd <= today
        let isCurrent: Bool = !isComplete && ws <= today

        var covered: Int = 0
        var beforeStart: Int = 0
        var remainingDays: Int = 0
        for i in 0..<7 {
            let d: Date = bounds[i]
            if d < firstDay { beforeStart += 1 }
            var inside: Bool = d >= firstDay
            if let last = lastDay, d > last {
                inside = false
            }
            if inside {
                covered += 1
                if d >= todayStart {
                    remainingDays += 1
                }
            }
        }
        // La date de début est souvent celle de la saisie : la semaine en cours reste entière quand le contrat y commence.
        if isCurrent && covered + beforeStart == 7 { covered = 7 }
        // Des heures qui changent en pleine semaine : personne ne sait combien étaient attendues.
        let isPartial: Bool = covered < 7 || (isComplete && hasNewHours)

        var daySeconds: [Int] = [Int](repeating: 0, count: 7)
        var pending: Int = 0
        for s in sessions {
            if s.start > today { continue }
            let effectiveEnd: Date = s.end ?? today
            if !overlaps(start: s.start, end: effectiveEnd, from: ws, to: weekEnd) { continue }
            if !s.isConfirmed {
                pending += 1
                continue
            }
            guard let done = s.seconds else {
                pending += 1
                continue
            }
            for i in 0..<7 {
                daySeconds[i] += share(minutes: done, start: s.kept?.start ?? s.start, end: s.kept?.end ?? effectiveEnd, from: bounds[i], to: bounds[i + 1])
            }
        }
        let dayDone: [Int] = daySeconds.map { $0 / 60 }
        let done: Int = daySeconds.reduce(0, +) / 60

        // Un jour de congé où tu as quand même bossé n'est plus un congé.
        var leaveDays: Int = 0
        var leaveMinutes: Int = 0
        for i in 0..<7 where dayDone[i] == 0 {
            guard leave.days.contains(where: { $0.start < bounds[i + 1] && $0.end > bounds[i] }) else { continue }
            leaveDays += 1
            for shift in leave.shifts where shift.start >= bounds[i] && shift.start < bounds[i + 1] {
                leaveMinutes += overlapMinutes(shift.start, shift.end, ws, weekEnd)
            }
        }
        let quota: Int = max(0, weeklyMinutes - leaveMinutes)

        var dayPlanned: [Int] = [Int](repeating: 0, count: 7)
        var plannedRemaining: Int = 0
        for p in planned where p.end > p.start {
            for i in 0..<7 {
                dayPlanned[i] += overlapMinutes(p.start, p.end, bounds[i], bounds[i + 1])
            }
            if !isComplete {
                plannedRemaining += overlapMinutes(p.start, p.end, max(today, ws), weekEnd)
            }
        }

        let projected: Int = done + plannedRemaining
        let status: WeekStatus
        if pending > 0 {
            status = .toConfirm
        } else if isCurrent && plannedRemaining == 0 && done < quota {
            status = .inProgress
        } else if projected == quota {
            status = .inContract
        } else if projected < quota && (isPartial || (leaveDays > 0 && leaveMinutes == 0)) {
            status = .excused
        } else if projected < quota {
            status = .under
        } else {
            status = .over
        }

        let iso: (year: Int, week: Int) = isoWeek(weekStart: ws, calendar: calendar)
        return WeekBalance(weekStart: ws,
                           weekEnd: weekEnd,
                           isoYear: iso.year,
                           isoWeek: iso.week,
                           monthKey: monthKey(weekStart: ws, calendar: calendar),
                           quotaMinutes: quota,
                           isPartial: isPartial,
                           leaveDays: leaveDays,
                           leaveMinutes: leaveMinutes,
                           doneMinutes: done,
                           plannedRemainingMinutes: plannedRemaining,
                           projectedMinutes: projected,
                           pendingCount: pending,
                           isCurrent: isCurrent,
                           isComplete: isComplete,
                           remainingDays: isComplete ? 0 : remainingDays,
                           status: status,
                           dayDone: dayDone,
                           dayPlanned: dayPlanned)
    }

    // MARK: Compteurs (106.4)

    /// Compteurs sur les semaines finies et comparables (`isComparable`), sans session à confirmer. Règle inconnue ou "non reporté" : tout à zéro,
    /// l'app ne présume rien. Reporté : solde cumulé depuis le début du contrat. Lissé sur le mois : solde du mois
    /// de la semaine la plus récente (mois du jeudi). Payé : seulement le trop, sur ce même mois.
    static func counters(weeks: [WeekBalance], rule: HoursCarryRule) -> HoursCounters {
        var counted: Int = 0
        var skipped: Int = 0
        for w in weeks where w.isComplete {
            if w.pendingCount > 0 {
                skipped += 1
            } else if w.isComparable {
                counted += 1
            }
        }
        var monthRef: Int = 0
        if let last = weeks.last {
            monthRef = last.monthKey
        }
        var netAll: Int = 0
        var netMonth: Int = 0
        var paidMonth: Int = 0
        for w in weeks where w.isComplete && w.isComparable {
            let delta: Int = w.doneMinutes - w.quotaMinutes
            netAll += delta
            if w.monthKey == monthRef {
                netMonth += delta
                if delta > 0 {
                    paidMonth += delta
                }
            }
        }
        var advance: Int = 0
        var catchUp: Int = 0
        var paid: Int = 0
        switch rule {
        case .unknown, .notCarried:
            break
        case .carried:
            advance = max(netAll, 0)
            catchUp = max(-netAll, 0)
        case .smoothedMonth:
            advance = max(netMonth, 0)
            catchUp = max(-netMonth, 0)
        case .paid:
            paid = paidMonth
        }
        return HoursCounters(rule: rule, advanceMinutes: advance, catchUpMinutes: catchUp,
                             paidExtraMinutes: paid, weeksCounted: counted, weeksSkippedPending: skipped)
    }

    // MARK: Distribution (106.6)

    /// Les 8 dernières semaines finies et comparables (`isComparable`), sans congé ni session à confirmer.
    static func distribution(weeks: [WeekBalance]) -> HoursDistribution? {
        var eligible: [WeekBalance] = weeks.filter { (w: WeekBalance) -> Bool in
            return w.isComplete && w.isComparable && w.leaveDays == 0
        }
        if eligible.count > 8 {
            eligible = Array(eligible.suffix(8))
        }
        if eligible.isEmpty { return nil }
        var sum: Int = 0
        var minV: Int = Int.max
        var maxV: Int = 0
        var over: Int = 0
        for w in eligible {
            sum += w.doneMinutes
            minV = min(minV, w.doneMinutes)
            maxV = max(maxV, w.doneMinutes)
            if w.doneMinutes > w.quotaMinutes {
                over += 1
            }
        }
        let n: Int = eligible.count
        let average: Int = Int((Double(sum) / Double(n)).rounded())
        return HoursDistribution(weeksCount: n,
                                 averageMinutes: average,
                                 minMinutes: minV,
                                 maxMinutes: maxV,
                                 overCount: over,
                                 recurrentOver: n >= 4 && over * 2 >= n,
                                 isSameQuota: Set(eligible.map { $0.quotaMinutes }).count == 1)
    }

    // MARK: Alerte de proximité (109)

    /// Alerte de proximité d'une limite (quota du contrat par défaut). `thresholdsMinutes` : seuils activés,
    /// par exemple [120, 60, 0] pour "2 h, 1 h, atteint". Le réalisé inclut la session en cours.
    /// Un seuil est franchi quand il reste ce temps ou moins. `suppressed` : congés, vacances, période bloquée.
    static func quotaAlert(doneMinutes: Int,
                           limitMinutes: Int,
                           thresholdsMinutes: [Int],
                           suppressed: Bool) -> QuotaAlertLevel {
        if suppressed || limitMinutes <= 0 || thresholdsMinutes.isEmpty { return .off }
        let remaining: Int = limitMinutes - doneMinutes
        var crossed: Bool = false
        for t in thresholdsMinutes where t >= 0 {
            if remaining <= t {
                crossed = true
            }
        }
        if !crossed { return .off }
        if remaining > 0 { return .remaining(minutes: remaining) }
        if remaining == 0 { return .reached }
        return .exceeded(overMinutes: -remaining)
    }

    // MARK: Suggestions (106.3, 106.7)

    static func suggestions(for week: WeekBalance) -> [HoursSuggestion] {
        if !week.isCurrent || week.status == .toConfirm { return [] }
        let delta: Int = week.projectedMinutes - week.quotaMinutes
        if delta == 0 { return [.nothingToChange] }
        if delta > 0 { return [.explainOver(minutes: delta)] }
        if week.remainingDays > 0 && !week.isLackExcused {
            return [.placeMissing(minutes: -delta, days: week.remainingDays)]
        }
        return []
    }

    /// Créneaux de ta durée habituelle pour faire ce qui manque. Nil s'ils ne tiennent pas dans les jours restants, ou s'ils sont
    /// trop loin de ton habitude pour être crédibles, ou au-delà de 10 h par jour.
    static func usualShifts(missing: Int, days: Int, usualDayMinutes: Int?) -> (count: Int, minutes: Int)? {
        guard let usual = usualDayMinutes, usual > 0, missing > 0 else { return nil }
        let count: Int = max(1, Int((Double(missing) / Double(usual)).rounded()))
        let each: Int = (missing + count - 1) / count
        if count > days || each * 2 < usual || each * 2 > usual * 3 || each > max(600, usual) { return nil }
        return (count, each)
    }
}

// MARK: - Textes

/// Phrases de l'écran, en français, tutoiement. Elles informent, jamais d'ordre ni de droit affirmé.
enum ContractHoursText {

    private static func two(_ n: Int) -> String {
        return n < 10 ? "0\(n)" : "\(n)"
    }

    /// "13 h", "1 h 14", "45 min", "0 h". Les valeurs négatives donnent "0 h".
    static func hours(_ minutes: Int) -> String {
        let m: Int = max(0, minutes)
        if m == 0 { return "0 h" }
        if m < 60 { return "\(m) min" }
        if m % 60 == 0 { return "\(m / 60) h" }
        return "\(m / 60) h \(two(m % 60))"
    }

    /// Nombre d'heures court pour une barre : "13", "11,5".
    static func shortHours(_ minutes: Int) -> String {
        let m: Int = max(0, minutes)
        if m % 60 == 0 { return "\(m / 60)" }
        let tenths: Int = Int((Double(m) / 6.0).rounded())
        return "\(tenths / 10),\(tenths % 10)"
    }

    /// Ce qui manque au planning, en créneaux comme les tiens. Nil quand « Reste » dit déjà tout.
    static func placeMissing(minutes: Int, days: Int, hasPlanning: Bool, usualDayMinutes: Int?) -> String? {
        let shifts: String? = ContractHoursBalance.usualShifts(missing: minutes, days: days, usualDayMinutes: usualDayMinutes)
            .map { $0.count == 1 ? "un créneau" : "\($0.count) créneaux de \(hours($0.minutes)) environ" }
        if hasPlanning { return "Il manque \(hours(minutes)) au planning" + (shifts.map { ", soit \($0)." } ?? ".") }
        return shifts.map { "Soit \($0)." }
    }

    /// 106.3 : la phrase claire de la semaine.
    static func headline(_ w: WeekBalance) -> String {
        let q: String = hours(w.quotaMinutes)
        if w.status == .toConfirm {
            return "Des sessions sont à confirmer : le total de la semaine n'est pas définitif."
        }
        if w.status == .excused {
            return w.leaveDays > 0 ? "\(hours(w.projectedMinutes)), semaine avec congé." : "\(hours(w.projectedMinutes)), semaine incomplète."
        }
        let delta: Int = w.projectedMinutes - w.quotaMinutes
        if w.isComplete {
            if delta == 0 { return "\(q) au total, ton contrat est atteint pile." }
            if delta > 0 { return "\(hours(delta)) au-dessus de ton contrat." }
            return "Il te manque \(hours(-delta)) pour tes \(q)."
        }
        let remaining: Int = max(w.quotaMinutes - w.doneMinutes, 0)
        if w.plannedRemainingMinutes == 0 {
            if w.doneMinutes < w.quotaMinutes { return "Il te reste \(hours(remaining)) pour tes \(q)." }
            if w.doneMinutes == w.quotaMinutes { return "\(q) au total, ton contrat est atteint pile." }
            return "Tu en es à \(hours(w.doneMinutes)), soit \(hours(delta)) de plus que ton contrat."
        }
        let first: String = remaining > 0 ? "Il te reste \(hours(remaining)) pour tes \(q)" : "Tu as déjà tes \(q)"
        var tail: String = "pile ton contrat"
        if delta > 0 {
            tail = "soit \(hours(delta)) de plus que ton contrat"
        } else if delta < 0 {
            tail = "soit \(hours(-delta)) de moins que ton contrat"
        }
        return "\(first), ton planning en prévoit \(hours(w.plannedRemainingMinutes)), tu finiras à \(hours(w.projectedMinutes)), \(tail)."
    }

    /// 109 : phrase d'alerte, ton neutre.
    static func alertTitle(_ level: QuotaAlertLevel) -> String {
        switch level {
        case .off:
            return ""
        case .remaining(let minutes):
            return "Plus que \(hours(minutes)) avant ton quota de la semaine."
        case .reached:
            return "Ton quota de la semaine est atteint."
        case .exceeded(let over):
            return "Tu es \(hours(over)) au-dessus de ton quota de la semaine."
        }
    }

    /// 106.6 : phrase sur la distribution, sans accuser.
    static func distributionSentence(_ d: HoursDistribution, quotaMinutes: Int?) -> String {
        let plural: String = d.overCount > 1 ? "s" : ""
        var text: String = "Tu as dépassé \(quotaMinutes.map { "tes " + hours($0) } ?? "ton contrat") \(d.overCount) semaine\(plural) sur \(d.weeksCount)."
        if d.recurrentOver {
            text += " Si ça devient une habitude, un avenant a peut-être été prévu : à vérifier dans ton contrat."
        }
        return text
    }
}
