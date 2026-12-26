import Foundation

/// Une ligne de la carte d'une semaine.
enum PlanningRow: Equatable, Identifiable {
    case line(PlanningWeekLine)
    /// Créneau tombé un jour de congé.
    case away(PlanningAwayShift)
    /// Congé sans créneau dessous, borné à la semaine.
    case leave(LeaveFact, first: Date, last: Date)
    case holiday(Date, String)
    /// Une leçon de conduite, un jour J : à toi, pas au taf.
    case personal(PlanningPersonal)

    var id: String {
        switch self {
        case .line(let line): return line.id
        case .away(let item): return "a\(item.shift.id.uuidString)"
        case .leave(let leave, let first, _): return "l\(leave.id.uuidString)\(first.timeIntervalSince1970)"
        case .holiday(let day, _): return "h\(day.timeIntervalSince1970)"
        case .personal(let item): return "p\(item.id)"
        }
    }

    var day: Date {
        switch self {
        case .line(let line): return line.start
        case .away(let item): return item.shift.start
        case .leave(_, let first, _): return first
        case .holiday(let day, _): return day
        case .personal(let item): return item.start
        }
    }
}

/// Ce que tes fonctions posent sur une semaine, sans compter d'heures.
struct PlanningPersonal: Equatable, Identifiable {
    let id: String
    let title: String
    let start: Date
    /// Nil : toute la journée.
    var end: Date? = nil
    let symbol: String
    /// Le taf ou le cours qui tombe dessus.
    var isBlocked: Bool = false
    /// L'écran qui s'ouvre.
    let moduleID: String

    /// Seulement ce que les fonctions actives connaissent.
    static func load(active: Set<String>, facts: AppFacts, calendar: Calendar) -> [PlanningPersonal] {
        return list(driving: active.contains(Driving.moduleID) ? DrivingData.load().lessons : [],
                    bigDays: active.contains("big_day") ? BigDaysData.load().days : [],
                    todos: active.contains(Todos.moduleID) ? Todos.open(TodosData.load()) : [], facts: facts, calendar: calendar)
    }

    static func list(driving: [DrivingLesson], bigDays: [BigDay], todos: [Todo] = [], facts: AppFacts, calendar: Calendar) -> [PlanningPersonal] {
        let lessons: [PlanningPersonal] = driving.map { (lesson: DrivingLesson) -> PlanningPersonal in
            PlanningPersonal(id: lesson.id, title: "Conduite", start: lesson.start, end: lesson.end, symbol: "car.fill",
                             isBlocked: Driving.clash(lesson, facts: facts, calendar: calendar) != nil, moduleID: Driving.moduleID)
        }
        let tasks: [PlanningPersonal] = todos.compactMap { (item: Todo) -> PlanningPersonal? in
            item.day.map { PlanningPersonal(id: item.id, title: item.text, start: calendar.startOfDay(for: $0), symbol: "checklist.unchecked", moduleID: Todos.moduleID) }
        }
        return lessons + tasks + bigDays.map { PlanningPersonal(id: $0.id, title: $0.name, start: calendar.startOfDay(for: $0.date), symbol: BigDays.symbol($0), moduleID: "big_day") }
    }
}

/// Une case du calendrier du mois ou de l'ajout.
struct PlanningDayCell: Equatable, Identifiable {
    enum State: Equatable {
        case empty
        case planned
        case waiting
        case done
        case away
    }

    let day: Date
    /// Jour d'un autre mois, montré pour finir la semaine.
    var isOutside: Bool = false
    var isToday: Bool = false
    var isPast: Bool = false
    var state: State = .empty
    /// Heures du taf ce jour-là, dans l'ordre.
    var hours: [DateInterval] = []
    var isConflict: Bool = false
    var hasClass: Bool = false
    var isBreak: Bool = false
    var isHoliday: Bool = false

    var id: Date { return day }
}

/// Ce que montrent les cartes de semaine et les cases du calendrier. Pur.
enum PlanningRows {
    /// Les lignes d'une semaine, dans l'ordre des jours. Avec du taf, les cours ne prennent pas de lignes : `classDays` les résume.
    static func rows(_ summary: PlanningWeekSummary, leaves: [LeaveFact], personal: [PlanningPersonal] = [], holiday: (Date) -> String?, calendar: Calendar) -> [PlanningRow] {
        let hasWork: Bool = !summary.away.isEmpty || summary.lines.contains(where: { $0.activity != .education })
        var result: [PlanningRow] = summary.lines.filter { !hasWork || !isPlainClass($0) }.map { PlanningRow.line($0) }
        result += summary.away.map { PlanningRow.away($0) }
        let last: Date = calendar.date(byAdding: .day, value: 6, to: summary.week.start) ?? summary.week.start
        for leave in leaves where !summary.away.contains(where: { $0.leave.id == leave.id }) {
            let first: Date = max(calendar.startOfDay(for: leave.startDay), summary.week.start)
            let end: Date = min(calendar.startOfDay(for: max(leave.startDay, leave.endDay)), last)
            if first <= end { result.append(.leave(leave, first: first, last: end)) }
        }
        for item in summary.days {
            guard let name = holiday(item.day), !result.contains(where: { calendar.isDate($0.day, inSameDayAs: item.day) }) else { continue }
            result.append(.holiday(item.day, name))
        }
        result += personal.filter { $0.start >= summary.week.start && $0.start < summary.week.end }.map { PlanningRow.personal($0) }
        return result.sorted { ($0.day, $0.id) < ($1.day, $1.id) }
    }

    /// Les lignes dont la précédente est du même jour : le jour ne se répète pas. Un congé de plusieurs jours garde ses dates.
    static func following(_ rows: [PlanningRow], calendar: Calendar) -> Set<String> {
        var result: Set<String> = []
        for (before, row) in zip(rows, rows.dropFirst()) {
            if case .leave = before { continue }
            if case .leave = row { continue }
            if calendar.isDate(before.day, inSameDayAs: row.day) { result.insert(row.id) }
        }
        return result
    }

    /// Jours de cours laissés hors des lignes, et leurs minutes.
    static func classDays(_ summary: PlanningWeekSummary, shown rows: [PlanningRow]) -> (days: Int, minutes: Int) {
        let hidden: [PlanningWeekLine] = summary.lines.filter { (l: PlanningWeekLine) -> Bool in isPlainClass(l) && !rows.contains(where: { $0.id == l.id }) }
        return (hidden.count, hidden.reduce(0) { $0 + $1.minutes })
    }

    /// Un cours de l'emploi du temps, sans rien à y faire.
    private static func isPlainClass(_ line: PlanningWeekLine) -> Bool {
        return line.activity == .education && line.state == .plain
    }

    /// Aucun taf cette semaine : des cours, un férié ou un congé ne l'empêchent pas d'être à remplir.
    static func isWorkless(_ rows: [PlanningRow]) -> Bool {
        return rows.allSatisfy { (row: PlanningRow) -> Bool in
            switch row {
            case .line(let line): return isPlainClass(line)
            case .away: return false
            case .leave, .holiday, .personal: return true
            }
        }
    }

    static func hasLeave(_ rows: [PlanningRow]) -> Bool {
        return rows.contains { (row: PlanningRow) -> Bool in
            if case .leave = row { return true }
            return false
        }
    }

    /// Les semaines entières qui touchent ce mois, du lundi au dimanche.
    static func monthWeeks(of month: Date, calendar: Calendar) -> [Date] {
        let range: (start: Date, end: Date) = StatsAggregator.range(period: .month, reference: month, calendar: calendar)
        var result: [Date] = []
        var week: Date = PlanningRules.weekStart(for: range.start, calendar: calendar)
        while week < range.end && result.count < 6 {
            result.append(week)
            week = PlanningRules.shiftWeek(week, by: 1, calendar: calendar)
        }
        return result
    }

    /// Les cases d'une semaine. `month` nil : aucun jour n'est « hors du mois ».
    static func cells(_ summary: PlanningWeekSummary, month: Date?, isBreak: (Date) -> Bool, isHoliday: (Date) -> Bool, now: Date,
                      calendar: Calendar) -> [PlanningDayCell] {
        let today: Date = calendar.startOfDay(for: now)
        return summary.days.map { (item: PlanningWeekDay) -> PlanningDayCell in
            var cell: PlanningDayCell = PlanningDayCell(day: item.day)
            cell.isOutside = month.map { !calendar.isDate($0, equalTo: item.day, toGranularity: .month) } ?? false
            cell.isToday = item.day == today
            cell.isPast = item.day < today
            cell.isBreak = isBreak(item.day)
            cell.isHoliday = isHoliday(item.day)
            cell.hasClass = item.lines.contains(where: { $0.activity == .education })
            let work: [PlanningWeekLine] = item.lines.filter { $0.activity == .work && $0.state != .skipped }
            let away: [PlanningAwayShift] = summary.away.filter { calendar.isDate($0.shift.start, inSameDayAs: item.day) }
            cell.isConflict = work.contains(where: { $0.isConflict })
            if !work.isEmpty {
                cell.hours = work.map { $0.planned ?? DateInterval(start: $0.start, end: max($0.start, $0.end ?? now)) }
                // Ce qui attend une réponse passe devant.
                if work.contains(where: { $0.isWaiting }) {
                    cell.state = .waiting
                } else {
                    cell.state = work.contains(where: { $0.state == .plain || $0.state == .running }) ? .planned : .done
                }
            } else if !away.isEmpty {
                cell.hours = away.map { DateInterval(start: $0.shift.start, end: max($0.shift.start, $0.shift.end)) }
                cell.state = .away
            } else if let skipped = item.lines.first(where: { $0.activity == .work }) {
                cell.hours = [DateInterval(start: skipped.start, end: max(skipped.start, skipped.end ?? skipped.start))]
                cell.state = .away
            }
            return cell
        }
    }

    /// « 14-18 », « 17:30-21 » : assez court pour une case.
    static func short(_ interval: DateInterval, calendar: Calendar) -> String {
        return "\(shortHour(interval.start, calendar: calendar))-\(shortHour(interval.end, calendar: calendar))"
    }

    private static func shortHour(_ date: Date, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.hour, .minute], from: date)
        let minute: Int = c.minute ?? 0
        return minute == 0 ? "\(c.hour ?? 0)" : "\(c.hour ?? 0):\(minute < 10 ? "0" : "")\(minute)"
    }

    /// Au-delà, « 14:28-18:03 » devient illisible dans une case.
    private static let widestLine: Int = 8

    /// Deux lignes au plus. Un créneau : début puis fin. Deux : un par ligne s'ils tiennent. Sinon : le premier, puis le nombre d'autres.
    static func cellLines(_ hours: [DateInterval], calendar: Calendar) -> [String] {
        guard let first = hours.first else { return [] }
        if hours.count == 1 { return [Formatting.clock(first.start, calendar: calendar), Formatting.clock(first.end, calendar: calendar)] }
        let lines: [String] = hours.map { short($0, calendar: calendar) }
        if hours.count == 2 && lines.allSatisfy({ $0.count <= widestLine }) { return lines }
        return [lines[0].count <= widestLine ? lines[0] : Formatting.clock(first.start, calendar: calendar), "+\(hours.count - 1)"]
    }

    /// Lu par VoiceOver : « Samedi 19 décembre, taf 14:00 à 18:00, à confirmer ».
    static func spoken(_ cell: PlanningDayCell, calendar: Calendar) -> String {
        var parts: [String] = [DonneesText.capitalized(DonneesText.dayTitle(cell.day, calendar: calendar))]
        if cell.isToday { parts[0] = "Aujourd'hui, \(DonneesText.dayTitle(cell.day, calendar: calendar))" }
        if !cell.hours.isEmpty {
            let ranges: [String] = cell.hours.map { "\(Formatting.clock($0.start, calendar: calendar)) à \(Formatting.clock($0.end, calendar: calendar))" }
            parts.append("taf \(ranges.joined(separator: " et "))")
        }
        switch cell.state {
        case .empty: break
        case .planned: parts.append("prévu")
        case .waiting: parts.append("à confirmer")
        case .done: parts.append("fait")
        case .away: parts.append("absent")
        }
        if cell.isConflict { parts.append("en double") }
        if cell.hasClass { parts.append("cours") }
        if cell.isHoliday { parts.append("férié") }
        if cell.isBreak { parts.append("vacances") }
        return parts.joined(separator: ", ")
    }

    /// « Aujourd'hui », « Dimanche 27 », « Vendredi 1er janvier » : le mois seulement quand il change.
    static func nextDay(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Aujourd'hui" }
        if calendar.isDate(date, equalTo: now, toGranularity: .month) { return AccueilRules.title(date, calendar: calendar) }
        let text: String = Formatting.dayTitle(date, calendar: calendar)
        return String(text.prefix(1)).uppercased() + String(text.dropFirst())
    }

    /// « dans 4 jours », « demain », « aujourd'hui ».
    static func countdown(to date: Date, now: Date, calendar: Calendar) -> String {
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if days <= 0 {
            let minutes: Int = max(1, Int((date.timeIntervalSince(now) / 60).rounded(.up)))
            return "dans \(minutes < 60 ? "\(minutes) min" : Formatting.duration(minutes: minutes))"
        }
        return days == 1 ? "demain" : "dans \(days) jours"
    }
}
