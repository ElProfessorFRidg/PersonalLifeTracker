import Foundation

/// Une rétro se regarde page par page : une semaine, un mois, une année ou un contrat entier.
enum RetroKind: String, Equatable {
    case week
    case month
    case year
    case job
}

struct Retro: Identifiable, Equatable {
    let kind: RetroKind
    let interval: DateInterval
    /// « Ta semaine », « Ton mois de décembre », « Ton année 2026 ».
    let title: String
    let pages: [RetroPage]
    /// À garder et à partager : jamais de lieu ni d'argent.
    let jar: RetroJar

    var theme: RetroTheme { return jar.theme }

    /// Les activités de la période, la première page les montre.
    var activities: [ActivityType] {
        if case .opening(let list)? = pages.first?.art { return list }
        return []
    }

    /// « Revoir ta semaine », « Revoir ton année 2026 »
    var againTitle: String { return "Revoir " + title.prefix(1).lowercased() + title.dropFirst() }

    var id: String { return Retro.id(kind, interval) }

    /// Garde la trace de celles déjà ouvertes ou masquées.
    static func id(_ kind: RetroKind, _ interval: DateInterval) -> String { return "\(kind.rawValue)-\(Int(interval.start.timeIntervalSince1970))" }
}

/// Le récap que l'Accueil montre en ce moment.
struct RetroOffer: Equatable {
    let retro: Retro
    /// Déjà ouvert : l'Accueil le garde en plus petit, pour le revoir.
    let isOpened: Bool
    /// Un autre vient d'arriver, mais celui-ci a été ouvert il y a peu.
    var again: Retro? = nil

    /// Ce qui se revoit depuis l'Accueil, en plus petit.
    var seen: RetroOffer? { return isOpened ? self : again.map { RetroOffer(retro: $0, isOpened: true) } }
}

struct RetroLine: Identifiable, Equatable {
    let title: String
    let value: String
    var id: String { return title }
}

/// Rétros déjà ouvertes, et rétros masquées de l'Accueil. Les deux restent dans Stats et dans Bilans.
enum RetroSeen {
    static let openedKey: String = "plt.recaps.opened"
    static let hiddenKey: String = "plt.recaps.hidden"

    static func set(_ raw: String) -> Set<String> {
        return Set(raw.split(separator: "\n").map { String($0) })
    }

    static func adding(_ id: String, to raw: String) -> String {
        if set(raw).contains(id) { return raw }
        return (raw.split(separator: "\n").map { String($0) } + [id]).suffix(40).joined(separator: "\n")
    }
}

/// Contenu d'une rétro et moment où l'Accueil la propose. Pur : seules les sessions confirmées comptent, comme partout.
enum RetroRules {
    /// Heure à partir de laquelle une période qui finit aujourd'hui peut se raconter.
    static let readyHour: Int = 18
    static let weekMinimum: Int = 2
    static let monthMinimum: Int = 3
    /// Comme le mois : un bilan affiché a toujours son récap.
    static let yearMinimum: Int = 3
    /// Sans session depuis deux semaines, l'app ne promet plus rien pour la période suivante.
    static let recentUse: TimeInterval = 14 * 86_400

    // MARK: Quand

    /// Les périodes à proposer maintenant, la plus rare d'abord : l'année du 20 décembre au 10 janvier, le mois de son dernier soir au 3,
    /// la semaine du dimanche soir au mardi.
    static func offered(now: Date, calendar: Calendar) -> [(kind: RetroKind, interval: DateInterval)] {
        var result: [(kind: RetroKind, interval: DateInterval)] = []
        let c: DateComponents = calendar.dateComponents([.month, .day, .hour, .weekday], from: now)
        let month: Int = c.month ?? 0
        let day: Int = c.day ?? 0
        if month == 12 && day >= 20 { result.append((.year, FactPeriods.year(now, calendar: calendar))) }
        if month == 1 && day <= 10 { result.append((.year, FactPeriods.year(now, calendar: calendar, offset: -1))) }
        let isEvening: Bool = (c.hour ?? 0) >= readyHour
        let current: DateInterval = FactPeriods.month(now, calendar: calendar)
        if isEvening, FactPeriods.day(now, calendar: calendar).end >= current.end { result.append((.month, current)) }
        if day <= 3 { result.append((.month, FactPeriods.month(now, calendar: calendar, offset: -1))) }
        if c.weekday == 1 && isEvening { result.append((.week, FactPeriods.week(now, calendar: calendar))) }
        if c.weekday == 2 || c.weekday == 3 { result.append((.week, FactPeriods.week(now, calendar: calendar, offset: -1))) }
        return result
    }

    /// La première pas encore ouverte qui a de quoi raconter. La plus rare déjà ouverte reste là, à revoir.
    static func offer(facts: AppFacts, opened: Set<String>, hidden: Set<String>, now: Date, calendar: Calendar) -> RetroOffer? {
        let job: Retro? = RetroJob.ending(facts, now: now, calendar: calendar).flatMap { make(contract: $0, facts: facts, gross: nil, now: now, calendar: calendar) }
            .flatMap { hidden.contains($0.id) ? nil : $0 }
        let shown: [(kind: RetroKind, interval: DateInterval)] = offered(now: now, calendar: calendar).filter { !hidden.contains(Retro.id($0.kind, $0.interval)) }
        func first(isOpened: Bool) -> Retro? {
            if let job, opened.contains(job.id) == isOpened { return job }
            for item in shown where opened.contains(Retro.id(item.kind, item.interval)) == isOpened {
                if let retro = make(item.kind, interval: item.interval, facts: facts, gross: nil, now: now, calendar: calendar) { return retro }
            }
            return nil
        }
        let again: Retro? = first(isOpened: true)
        if let new = first(isOpened: false) { return RetroOffer(retro: new, isOpened: false, again: again) }
        return again.map { RetroOffer(retro: $0, isOpened: true) }
    }

    // MARK: Rappels

    /// Ce qui est fait, confirmé ou pas encore, plus ce qui reste au planning : une prévision, dite avec « ≈ ».
    private static func workMinutes(_ period: DateInterval, facts: AppFacts, now: Date, calendar: Calendar) -> Int {
        let ahead: Int = facts.shifts.filter {
            $0.activity == .work && $0.start > now && $0.start >= period.start && $0.start < period.end && !PlanningWeekRules.isOnLeave($0, leaves: facts.leaves, calendar: calendar)
        }.reduce(0) { $0 + $1.minutes }
        return ahead + facts.minutes(in: period, activity: .work, now: now, calendar: calendar)
            + facts.minutes(in: period, activity: .work, waiting: true, now: now, calendar: calendar)
    }

    /// « ≈ 52 h de taf, 8 h de plus que le mois d'avant. »
    static func monthLine(_ month: DateInterval, facts: AppFacts, now: Date, calendar: Calendar) -> String {
        let hours: Int = workMinutes(month, facts: facts, now: now, calendar: calendar) / 60
        if hours == 0 { return "Tes heures, ta plus longue journée, ton jour le plus chargé." }
        let before: Int = workMinutes(FactPeriods.month(month.start, calendar: calendar, offset: -1), facts: facts, now: now, calendar: calendar) / 60
        let total: String = "≈\u{00A0}\(hours) h de taf"
        if before == 0 { return "\(total). Et ta plus longue journée ?" }
        if hours == before { return "\(total), pile comme le mois d'avant." }
        return "\(total), \(abs(hours - before)) h de \(hours > before ? "plus" : "moins") que le mois d'avant."
    }

    /// Le 31 décembre : toute l'année.
    static func yearLine(_ month: DateInterval, facts: AppFacts, now: Date, calendar: Calendar) -> String {
        let hours: Int = workMinutes(FactPeriods.year(month.start, calendar: calendar), facts: facts, now: now, calendar: calendar) / 60
        return hours == 0 ? "Tes heures, ton plus gros mois, ta plus longue journée." : "≈\u{00A0}\(hours) h de taf cette année. Devine ton plus gros mois."
    }

    /// Le dimanche soir et le dernier soir du mois, à l'heure où la rétro s'ouvre. Seulement s'il y a de quoi raconter : quelqu'un qui n'a
    /// rien noté n'est pas relancé. `announcesWeek` faux quand un autre rappel du dimanche parle déjà de la semaine.
    static func reminders(facts: AppFacts, announcesWeek: Bool, now: Date, calendar: Calendar) -> [ModuleReminder] {
        var list: [ModuleReminder] = []
        for offset in 0...1 {
            let month: DateInterval = FactPeriods.month(now, calendar: calendar, offset: offset)
            guard let date = lastEvening(month, calendar: calendar), date > now, hasSomething(facts, in: month, offset: offset, now: now) else { continue }
            let isDecember: Bool = calendar.component(.month, from: month.start) == 12
            let name: String = isDecember ? title(.year, interval: month, calendar: calendar) : title(.month, interval: month, calendar: calendar)
            list.append(ModuleReminder(key: "month\(offset)", date: date, title: "\(name) en chiffres",
                                       body: isDecember ? yearLine(month, facts: facts, now: now, calendar: calendar) : monthLine(month, facts: facts, now: now, calendar: calendar)))
        }
        if let job = RetroJob.reminder(facts, now: now, calendar: calendar) {
            // Un seul par soir : la fin d'un contrat n'arrive pas tous les mois.
            list.removeAll { calendar.isDate($0.date, inSameDayAs: job.date) }
            list.append(job)
        }
        if !announcesWeek { return list }
        for offset in 0...1 {
            let week: DateInterval = FactPeriods.week(now, calendar: calendar, offset: offset)
            guard let date = lastEvening(week, calendar: calendar), date > now, hasSomething(facts, in: week, offset: offset, now: now),
                  !list.contains(where: { $0.date == date }) else { continue }
            let next: String? = WeekAheadRules.summary(FactPeriods.week(now, calendar: calendar, offset: offset + 1), facts: facts, calendar: calendar)
            list.append(ModuleReminder(key: "week\(offset)", date: date, title: "Ta semaine en chiffres",
                                       body: next.map { "Et la suivante : \($0)" } ?? "Une minute pour voir ce que t'as fait."))
        }
        return list
    }

    private static func lastEvening(_ interval: DateInterval, calendar: Calendar) -> Date? {
        return calendar.date(byAdding: .day, value: -1, to: interval.end)
            .flatMap { calendar.date(bySettingHour: readyHour, minute: 0, second: 0, of: $0) }
    }

    /// Période en cours : deux sessions déjà notées, ou encore à faire. Suivante : aussi un contrat en cours, si l'app a servi il y a peu.
    private static func hasSomething(_ facts: AppFacts, in interval: DateInterval, offset: Int, now: Date) -> Bool {
        let planned: Int = facts.shifts.filter { $0.start >= interval.start && $0.start < interval.end }.count
        if BilansStats.tracked(facts, in: interval).count + planned >= weekMinimum { return true }
        guard offset > 0, let last = facts.sessions.last?.start, now.timeIntervalSince(last) < recentUse else { return false }
        return facts.contracts.contains(where: { $0.start < interval.end && ($0.end ?? interval.end) >= interval.end })
    }

    // MARK: Quoi

    /// Nil quand il n'y a pas assez de sessions. `gross` : brut estimé déjà écrit, nil si la Paie est coupée ou les montants masqués.
    static func make(_ kind: RetroKind, interval: DateInterval, facts all: AppFacts, gross: String?, tips: String? = nil, now: Date, calendar: Calendar) -> Retro? {
        return make(kind, interval: interval, contract: nil, facts: all, gross: gross, tips: tips, now: now, calendar: calendar)
    }

    /// Un contrat entier, avec les heures de ce job seulement.
    static func make(contract: ContractFact, facts: AppFacts, gross: String?, tips: String? = nil, now: Date, calendar: Calendar) -> Retro? {
        guard let interval = RetroJob.interval(contract, calendar: calendar) else { return nil }
        return make(.job, interval: interval, contract: contract, facts: RetroJob.facts(contract, in: facts, calendar: calendar), gross: gross, tips: tips, now: now, calendar: calendar)
    }

    private static func make(_ kind: RetroKind, interval: DateInterval, contract: ContractFact?, facts all: AppFacts, gross: String?, tips: String?, now: Date, calendar: Calendar) -> Retro? {
        let facts: AppFacts = all.confirmed
        // Un contrat ne raconte que le taf : les cours restent pour compter les vrais jours de repos.
        var told: AppFacts = facts
        if kind == .job { told.sessions = facts.sessions.filter { $0.activity == .work } }
        let r: BLRecap = BilansStats.recap(facts: told, in: interval, now: now, calendar: calendar)
        let minimum: Int = kind == .week ? weekMinimum : kind == .month ? monthMinimum : yearMinimum
        if r.sessionCount < minimum { return nil }

        let figures: RetroFigures = RetroFigures(kind: kind, interval: interval, facts: facts, recap: r, now: now, calendar: calendar)
        let waiting: Int = BilansStats.tracked(all, in: interval).filter { !$0.isConfirmed && (kind != .job || $0.activity == .work) }.count
        let change: String? = comparison(kind, activity: figures.main, minutes: figures.mainMinutes, facts: facts, interval: interval, now: now,
                                         calendar: calendar)
        let isWeek: Bool = kind == .week
        let pages: [RetroPage] = RetroPages.all(figures, change: change, waiting: waiting,
                                                contract: isWeek ? contractPage(facts: all, interval: interval, now: now, calendar: calendar) : nil,
                                                next: isWeek ? nextWeekPage(facts: facts, interval: interval, calendar: calendar) : nil,
                                                gross: isWeek ? nil : gross, tips: isWeek ? nil : tips,
                                                ending: contract.map { RetroJob.ending($0.kind) } ?? ending(kind, interval: interval, now: now, calendar: calendar))
        let looks: [RetroLook] = figures.theme.looks(pages.map { ($0.art, $0.look) })
        let dressed: [RetroPage] = zip(pages, looks).map { (page: RetroPage, look: RetroLook) -> RetroPage in
            var page: RetroPage = page
            page.look = look
            return page
        }
        return Retro(kind: kind, interval: interval, title: contract.map { RetroJob.title($0.kind) } ?? title(kind, interval: interval, calendar: calendar), pages: dressed,
                     jar: RetroPages.jar(figures))
    }

    /// Les mois de l'année qui ont leur récap, dans l'ordre.
    static func months(of year: DateInterval, facts: AppFacts, calendar: Calendar) -> [DateInterval] {
        let confirmed: AppFacts = facts.confirmed
        return (0..<12).compactMap { (offset: Int) -> DateInterval? in
            let month: DateInterval = FactPeriods.month(year.start, calendar: calendar, offset: offset)
            return BilansStats.tracked(confirmed, in: month).count >= monthMinimum ? month : nil
        }
    }

    static func title(_ kind: RetroKind, interval: DateInterval, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.year, .month], from: interval.start)
        switch kind {
        case .week: return "Ta semaine"
        case .month:
            let month: String = DonneesText.months[max(0, min(11, (c.month ?? 1) - 1))]
            let isVowel: Bool = month.first.map { "aeiou".contains($0) } ?? false
            return "Ton mois \(isVowel ? "d'" : "de ")\(month)"
        case .year: return "Ton année \(c.year ?? 0)"
        case .job: return RetroJob.title(.autre)
        }
    }

    // MARK: Pages

    /// « 2 h de plus que la semaine d'avant ». Nil sans période d'avant, ou quand celle-ci n'est pas finie : la comparaison serait fausse.
    private static func comparison(_ kind: RetroKind, activity: ActivityType, minutes: Int, facts: AppFacts, interval: DateInterval, now: Date,
                                   calendar: Calendar) -> String? {
        let before: DateInterval
        let name: String
        switch kind {
        case .week:
            before = FactPeriods.week(interval.start, calendar: calendar, offset: -1)
            name = "la semaine d'avant"
        case .month:
            before = FactPeriods.month(interval.start, calendar: calendar, offset: -1)
            name = "le mois d'avant"
        case .year:
            before = FactPeriods.year(interval.start, calendar: calendar, offset: -1)
            name = "l'année d'avant"
        case .job:
            return nil
        }
        guard isOver(interval, now: now, calendar: calendar), let first = facts.sessions.first(where: { $0.activity == activity })?.start,
              first < before.start else { return nil }
        let old: Int = facts.minutes(in: before, activity: activity, now: now, calendar: calendar)
        if old == 0 { return nil }
        if minutes == old { return "comme \(name)" }
        return "\(hours(abs(minutes - old))) de \(minutes > old ? "plus" : "moins") que \(name)"
    }

    /// Finie, ou à son dernier soir.
    private static func isOver(_ interval: DateInterval, now: Date, calendar: Calendar) -> Bool {
        if interval.end <= now { return true }
        return FactPeriods.day(now, calendar: calendar).end >= interval.end && calendar.component(.hour, from: now) >= readyHour
    }

    /// Le même écart que Mon contrat. Rien tant qu'il reste du taf prévu dans la semaine.
    private static func contractPage(facts: AppFacts, interval: DateInterval, now: Date, calendar: Calendar) -> RetroPage? {
        if facts.withoutLeaveShifts(calendar: calendar).shifts.contains(where: { $0.activity == .work && $0.end > now && $0.start < interval.end }) { return nil }
        guard let target = ContractHoursInputs.target(facts: facts, week: interval, now: now, calendar: calendar) else { return nil }
        let kept: [SessionFact] = facts.sessions.filter { $0.activity == .work && $0.start >= interval.start && $0.start < interval.end }
        let inputs: [HoursSessionInput] = ContractHoursInputs.sessions(kept, base: facts.base, now: now, calendar: calendar)
        let done: Int = inputs.filter { $0.isConfirmed }.reduce(0) { $0 + ($1.minutes ?? 0) }
        let waiting: Int = inputs.filter { !$0.isConfirmed }.reduce(0) { $0 + ($1.minutes ?? 0) }
        guard let gap = HoursGap.of(done: done, waiting: waiting, contract: target.minutes, isFinished: true, isLackExcused: target.isLackExcused) else { return nil }
        let all: Int = done + waiting
        let unit: Int = RetroCount.unit([max(all, target.minutes)])
        return RetroPage(id: "contrat", look: .contract,
                         art: .crate(done: RetroCount.pieces(all, unit: unit), target: RetroCount.pieces(target.minutes, unit: unit)), title: gap.text,
                         rows: [RetroRow(id: 0, title: "Fait", detail: "", value: hours(all)),
                                RetroRow(id: 1, title: "Contrat", detail: "", value: hours(target.minutes))], isSideBySide: true)
    }

    private static func nextWeekPage(facts: AppFacts, interval: DateInterval, calendar: Calendar) -> RetroPage? {
        let next: DateInterval = FactPeriods.week(interval.end, calendar: calendar)
        let shifts: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.activity == .work && $0.start >= next.start && $0.start < next.end }
        guard let first = shifts.first else { return nil }
        let day: String = DonneesText.weekdays[max(0, min(6, calendar.component(.weekday, from: first.start) - 1))]
        let minutes: Int = shifts.reduce(0) { $0 + $1.minutes }
        return RetroPage(id: "suite", look: .calm, art: .queue(.work, RetroCount.pieces(minutes, unit: RetroCount.unit([minutes]))), kicker: "Et la semaine d'après", big: [hours(minutes)], minutes: minutes,
                         text: "Ça reprend **\(day) à \(Formatting.clock(first.start, calendar: calendar))**.")
    }

    private static func ending(_ kind: RetroKind, interval: DateInterval, now: Date, calendar: Calendar) -> String {
        switch kind {
        case .week: return "Bien joué. Belle semaine à toi."
        case .month: return "Bien joué. Au mois prochain."
        case .year:
            if interval.end > now { return "Bien joué. L'année n'est pas finie, profites-en." }
            return "Bien joué. Belle année \(calendar.component(.year, from: interval.start) + 1) à toi."
        case .job: return RetroJob.ending(ContractKind.autre)
        }
    }

    private static func hours(_ minutes: Int) -> String { return RetroPages.hours(minutes) }
}
