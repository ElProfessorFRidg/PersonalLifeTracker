import Foundation

/// Une rétro se regarde page par page : une semaine, un mois ou une année.
enum RetroKind: String, Equatable {
    case week
    case month
    case year
}

struct RetroPage: Identifiable, Equatable {
    let id: String
    let tone: PLTTone
    let label: String
    let value: String
    let text: String
}

struct Retro: Identifiable, Equatable {
    let kind: RetroKind
    let interval: DateInterval
    /// « Ta semaine », « Ton mois de décembre », « Ton année 2026 ».
    let title: String
    let pages: [RetroPage]
    /// Lignes de la dernière page et de l'image partagée : jamais de lieu ni d'argent.
    let summary: [RetroLine]
    let ending: String

    /// « Ta semaine en chiffres »
    var headline: String { return "\(title) en chiffres" }

    /// Garde la trace de celles déjà vues.
    var id: String { return "\(kind.rawValue)-\(Int(interval.start.timeIntervalSince1970))" }
}

struct RetroLine: Identifiable, Equatable {
    let title: String
    let value: String
    var id: String { return title }
}

/// Rétros déjà regardées ou masquées : l'Accueil ne les repropose pas, elles restent dans Bilans.
enum RetroSeen {
    static let key: String = "plt.recaps.seen"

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
    static let yearMinimum: Int = 10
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

    /// La première pas encore vue qui a de quoi raconter.
    static func waiting(facts: AppFacts, seen: Set<String>, now: Date, calendar: Calendar) -> Retro? {
        for item in offered(now: now, calendar: calendar) {
            guard let retro = make(item.kind, interval: item.interval, facts: facts, gross: nil, now: now, calendar: calendar),
                  !seen.contains(retro.id) else { continue }
            return retro
        }
        return nil
    }

    // MARK: Rappels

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
                                       body: isDecember ? "Tes heures, ton plus gros mois, ta plus longue journée. Une minute, pas plus."
                                                        : "Tes heures, ta plus longue journée, ton jour le plus chargé. Une minute, pas plus."))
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
    static func make(_ kind: RetroKind, interval: DateInterval, facts all: AppFacts, gross: String?, now: Date, calendar: Calendar) -> Retro? {
        var facts: AppFacts = all
        facts.sessions = all.sessions.filter { $0.isConfirmed && $0.end != nil }
        let r: BLRecap = BilansStats.recap(facts: facts, in: interval, now: now, calendar: calendar)
        let minimum: Int = kind == .week ? weekMinimum : kind == .month ? monthMinimum : yearMinimum
        if r.sessionCount < minimum { return nil }

        var pages: [RetroPage] = []
        let waiting: Int = BilansStats.tracked(all, in: interval).filter { !$0.isConfirmed }.count
        if r.workMinutes > 0 {
            let days: String = "en \(DonneesText.plural(r.workedDays, "jour", "jours"))"
            let change: String = comparison(kind, minutes: r.workMinutes, facts: facts, interval: interval, now: now, calendar: calendar)
                .map { ", \($0)" } ?? ""
            let left: String = waiting == 0 ? "" : waiting == 1 ? " 1 session à confirmer n'est pas comptée."
                : " \(waiting) sessions à confirmer ne sont pas comptées."
            pages.append(RetroPage(id: "taf", tone: .work, label: "Ton taf", value: hours(r.workMinutes), text: "\(days)\(change).\(left)"))
        }
        if kind == .week, let page = contractPage(facts: all, interval: interval, now: now, calendar: calendar) { pages.append(page) }
        if r.studyMinutes > 0 {
            pages.append(RetroPage(id: "cours", tone: .study, label: "Tes cours", value: hours(r.studyMinutes), text: studyText(kind)))
        }
        if kind == .year, let page = busiestMonth(facts: facts, interval: interval, now: now, calendar: calendar) { pages.append(page) }
        if let day = r.longestDay, r.workedDays >= 2 {
            pages.append(RetroPage(id: "record", tone: .work, label: "Ta plus longue journée", value: hours(r.longestDayMinutes),
                                   text: "C'était \(DonneesText.day(day, calendar: calendar))."))
        }
        if kind != .week, let page = weekdayPage(facts: facts, interval: interval, now: now, calendar: calendar) { pages.append(page) }
        if kind != .week, let place = r.topPlace {
            pages.append(RetroPage(id: "lieu", tone: .neutral, label: "Ton lieu", value: place, text: "C'est là que t'as passé le plus d'heures."))
        }
        if let money = gross, kind != .week {
            pages.append(RetroPage(id: "brut", tone: .neutral, label: "Estimation", value: money, text: "brut, sans majoration."))
        }
        if kind == .week, let page = nextWeekPage(facts: facts, interval: interval, calendar: calendar) { pages.append(page) }
        return Retro(kind: kind, interval: interval, title: title(kind, interval: interval, calendar: calendar), pages: pages,
                     summary: summary(r, calendar: calendar), ending: ending(kind, interval: interval, now: now, calendar: calendar))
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
        }
    }

    // MARK: Pages

    /// « 2 h de plus que la semaine d'avant ». Nil sans période d'avant, ou quand celle-ci n'est pas finie : la comparaison serait fausse.
    private static func comparison(_ kind: RetroKind, minutes: Int, facts: AppFacts, interval: DateInterval, now: Date, calendar: Calendar) -> String? {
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
        }
        guard isOver(interval, now: now, calendar: calendar), let first = facts.sessions.first(where: { $0.activity == .work })?.start,
              first < before.start else { return nil }
        let old: Int = facts.minutes(in: before, activity: .work, now: now, calendar: calendar)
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
        if facts.shifts.contains(where: { $0.activity == .work && $0.end > now && $0.start < interval.end }) { return nil }
        guard let target = ContractHoursInputs.target(facts: facts, week: interval, now: now, calendar: calendar) else { return nil }
        let kept: [SessionFact] = facts.sessions.filter { $0.activity == .work && $0.start >= interval.start && $0.start < interval.end }
        let inputs: [HoursSessionInput] = ContractHoursInputs.sessions(kept, base: facts.base, now: now, calendar: calendar)
        let done: Int = inputs.filter { $0.isConfirmed }.reduce(0) { $0 + ($1.minutes ?? 0) }
        let waiting: Int = inputs.filter { !$0.isConfirmed }.reduce(0) { $0 + ($1.minutes ?? 0) }
        guard let gap = HoursGap.of(done: done, waiting: waiting, contract: target.minutes, isFinished: true, isLackExcused: target.isLackExcused) else { return nil }
        let contract: String = hours(target.minutes)
        if gap == .even { return RetroPage(id: "contrat", tone: .work, label: "Ton contrat", value: contract, text: "Pile ce qui était prévu.") }
        return RetroPage(id: "contrat", tone: .work, label: "Ton contrat", value: gap.text, text: "Il prévoit \(contract) par semaine.")
    }

    private static func studyText(_ kind: RetroKind) -> String {
        switch kind {
        case .week: return "de cours cette semaine-là."
        case .month: return "de cours dans le mois."
        case .year: return "de cours dans l'année."
        }
    }

    private static func busiestMonth(facts: AppFacts, interval: DateInterval, now: Date, calendar: Calendar) -> RetroPage? {
        var totals: [Int: Int] = [:]
        for s in facts.sessions where s.activity == .work && s.start >= interval.start && s.start < interval.end {
            totals[calendar.component(.month, from: s.start), default: 0] += s.countedMinutes(base: facts.base, now: now, calendar: calendar)
        }
        guard totals.count >= 2, let best = totals.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) else { return nil }
        return RetroPage(id: "mois", tone: .work, label: "Ton plus gros mois", value: DonneesText.capitalized(DonneesText.months[best.key - 1]),
                         text: "\(hours(best.value)) de taf.")
    }

    private static func weekdayPage(facts: AppFacts, interval: DateInterval, now: Date, calendar: Calendar) -> RetroPage? {
        var totals: [Int: Int] = [:]
        for s in facts.sessions where s.activity == .work && s.start >= interval.start && s.start < interval.end {
            totals[calendar.component(.weekday, from: s.start), default: 0] += s.countedMinutes(base: facts.base, now: now, calendar: calendar)
        }
        let ranked: [(key: Int, value: Int)] = totals.sorted { $0.value > $1.value }
        guard ranked.count >= 2, ranked[0].value > ranked[1].value else { return nil }
        return RetroPage(id: "jour", tone: .work, label: "Ton jour le plus chargé", value: DonneesText.capitalized(DonneesText.weekdays[ranked[0].key - 1]),
                         text: "\(hours(ranked[0].value)) à lui tout seul.")
    }

    private static func nextWeekPage(facts: AppFacts, interval: DateInterval, calendar: Calendar) -> RetroPage? {
        let next: DateInterval = FactPeriods.week(interval.end, calendar: calendar)
        let shifts: [ShiftFact] = facts.shifts.filter { $0.activity == .work && $0.start >= next.start && $0.start < next.end }
        guard let first = shifts.first else { return nil }
        let day: String = DonneesText.weekdays[max(0, min(6, calendar.component(.weekday, from: first.start) - 1))]
        return RetroPage(id: "suite", tone: .neutral, label: "Et ensuite", value: hours(shifts.reduce(0) { $0 + $1.minutes }),
                         text: "de taf la semaine suivante, à partir de \(day) \(Formatting.clock(first.start, calendar: calendar)).")
    }

    // MARK: Résumé

    private static func summary(_ r: BLRecap, calendar: Calendar) -> [RetroLine] {
        var lines: [RetroLine] = []
        if r.workMinutes > 0 {
            lines.append(RetroLine(title: "Taf", value: hours(r.workMinutes)))
            lines.append(RetroLine(title: "Jours travaillés", value: "\(r.workedDays)"))
        }
        if r.studyMinutes > 0 { lines.append(RetroLine(title: "Cours", value: hours(r.studyMinutes))) }
        if r.longestDay != nil { lines.append(RetroLine(title: "Plus longue journée", value: hours(r.longestDayMinutes))) }
        return lines
    }

    private static func ending(_ kind: RetroKind, interval: DateInterval, now: Date, calendar: Calendar) -> String {
        switch kind {
        case .week: return "Bien joué. Belle semaine à toi."
        case .month: return "Bien joué. Au mois prochain."
        case .year:
            if interval.end > now { return "Bien joué. L'année n'est pas finie, profites-en." }
            return "Bien joué. Belle année \(calendar.component(.year, from: interval.start) + 1) à toi."
        }
    }

    private static func hours(_ minutes: Int) -> String { return DonneesText.glued(ContractHoursText.hours(minutes)) }
}
