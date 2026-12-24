import Foundation

// Les pages d'une rétro : une couleur, un motif et un seul fait par page. Pur : seules les sessions confirmées comptent.
// Une page sans assez de données n'existe pas, plutôt qu'un chiffre qui trompe.

struct RetroRow: Identifiable, Equatable {
    let id: Int
    let title: String
    let detail: String
    let value: String
}

struct RetroChoice: Identifiable, Equatable {
    var id: String { return title }
    let title: String
    let isRight: Bool
}

struct RetroPage: Identifiable, Equatable {
    let id: String
    let look: RetroLook
    let art: RetroArt
    /// Petite ligne au-dessus.
    var kicker: String = ""
    /// Très grand, une ligne chacun.
    var big: [String] = []
    /// Le grand chiffre compte jusqu'à ces minutes.
    var minutes: Int? = nil
    var title: String = ""
    var axis: [String] = []
    var peak: Int? = nil
    var rows: [RetroRow] = []
    /// Une ligne ou deux. Les mots entre ** sont en gras.
    var text: String = ""
    /// Devinette : la bonne réponse est racontée par la page suivante.
    var choices: [RetroChoice] = []

    /// Dernière page : le ticket à garder.
    var isTicket: Bool { return art == .ticket }

    /// Tout ce que la page dit, sans les marques de gras.
    var spoken: String {
        let lines: [String] = rows.map { [$0.title, $0.detail, $0.value].filter { !$0.isEmpty }.joined(separator: ", ") }
        return ([kicker] + [big.joined(separator: " "), title] + lines + [text.replacingOccurrences(of: "**", with: "")])
            .filter { !$0.isEmpty }.joined(separator: ". ")
    }
}

/// Ce qui s'imprime sur le ticket : des heures et des jours, jamais de lieu ni d'argent.
struct RetroTicket: Equatable {
    let value: String
    let caption: String
    let facts: [RetroLine]
    /// Le long du bord : « 2026 », « Nov. », « S47 ».
    let edge: String
    let serial: String
    /// Pétales des deux anneaux : les jours travaillés et les sessions.
    let days: Int
    let sessions: Int
    let pulse: [Double]
}

/// Compte une fois ce que toutes les pages racontent.
struct RetroFigures {
    let kind: RetroKind
    let interval: DateInterval
    let facts: AppFacts
    let now: Date
    let calendar: Calendar
    /// Taf et cours confirmés de la période.
    let sessions: [SessionFact]
    /// Le taf, ou les cours pour qui n'a pas de taf.
    let main: ActivityType
    let recap: BLRecap

    init(kind: RetroKind, interval: DateInterval, facts: AppFacts, recap: BLRecap, now: Date, calendar: Calendar) {
        self.kind = kind
        self.interval = interval
        self.facts = facts
        self.now = now
        self.calendar = calendar
        self.recap = recap
        sessions = BilansStats.tracked(facts, in: interval)
        main = recap.workMinutes > 0 ? .work : .education
    }

    var isWork: Bool { return main == .work }
    /// Le même numéro que dans Mon contrat.
    var week: Int { return ContractHoursBalance.isoWeek(weekStart: interval.start, calendar: calendar).week }
    var mainMinutes: Int { return isWork ? recap.workMinutes : recap.studyMinutes }
    var mainSessions: [SessionFact] { return sessions.filter { $0.activity == main } }
    var mainDays: [Date] { return Set(mainSessions.map { calendar.startOfDay(for: $0.start) }).sorted() }

    func minutes(_ s: SessionFact) -> Int { return s.countedMinutes(base: facts.base, now: now, calendar: calendar) }

    /// Douze mois, de janvier à décembre.
    var months: [Int] {
        var list: [Int] = Array(repeating: 0, count: 12)
        for s in mainSessions { list[calendar.component(.month, from: s.start) - 1] += minutes(s) }
        return list
    }

    /// Sept jours, de lundi à dimanche.
    func weekdays(of list: [SessionFact]) -> [Int] {
        var result: [Int] = Array(repeating: 0, count: 7)
        for s in list { result[BilansStats.weekdayIndex(s.start, calendar: calendar) - 1] += minutes(s) }
        return result
    }

    /// Pour chaque heure de la journée : les minutes passées et le nombre de jours qui passent par là.
    var hours: (minutes: [Int], days: [Int]) {
        var total: [Int] = Array(repeating: 0, count: 24)
        var seen: [Set<Date>] = Array(repeating: [], count: 24)
        for s in mainSessions {
            guard let end = s.end else { continue }
            let day: Date = calendar.startOfDay(for: s.start)
            var cursor: Date = s.start
            var guardrail: Int = 0
            while cursor < end && guardrail < 25 {
                let hour: Int = calendar.component(.hour, from: cursor)
                let next: Date = min(end, calendar.dateInterval(of: .hour, for: cursor)?.end ?? end)
                total[hour] += Int(next.timeIntervalSince(cursor) / 60)
                seen[hour].insert(day)
                cursor = next
                guardrail += 1
            }
        }
        return (total, seen.map { $0.count })
    }

    /// Douze valeurs qui font onduler les rosaces : les mois d'une année, sinon la période en douze parts.
    var pulse: [Double] {
        if kind == .year { return months.map { Double($0) } }
        var list: [Double] = Array(repeating: 0, count: 12)
        for s in sessions {
            let place: Double = s.start.timeIntervalSince(interval.start) / max(1, interval.duration) * 12
            list[max(0, min(11, Int(place)))] += Double(minutes(s))
        }
        return list
    }
}

enum RetroPages {
    static let maximumRows: Int = 4
    /// Une coupure plus courte n'a rien de spécial.
    static let calmMinimum: Int = 4
    static let habitMinimum: Int = 3
    private static let monthLetters: [String] = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]
    private static let weekdayShort: [String] = ["lun", "mar", "mer", "jeu", "ven", "sam", "dim"]

    /// `change` : la phrase face à la période d'avant. `waiting` : sessions pas encore confirmées, laissées de côté.
    static func all(_ f: RetroFigures, change: String?, waiting: Int, contract: RetroPage?, next: RetroPage?, gross: String?, ending: String) -> [RetroPage] {
        var pages: [RetroPage] = [opening(f), total(f, change: change, waiting: waiting)]
        if let page = contract { pages.append(page) }
        if f.kind == .week {
            if let page = weekDays(f) { pages.append(page) }
            if let page = next { pages.append(page) }
            pages.append(ticketPage(ending))
            return pages
        }
        if let page = share(f) { pages.append(page) }
        let month: RetroPage? = f.kind == .year ? months(f) : nil
        let day: RetroPage? = weekdays(f)
        if month != nil, let riddle = monthRiddle(f) {
            pages.append(riddle)
        }
        if let page = month { pages.append(page) }
        if !pages.contains(where: { !$0.choices.isEmpty }), day != nil, let riddle = weekdayRiddle(f) { pages.append(riddle) }
        if let page = day { pages.append(page) }
        pages += [places(f), duo(f), rushHour(f), record(f), f.kind == .year ? calm(f) : nil, nights(f)].compactMap { $0 }
        if let money = gross {
            pages.append(RetroPage(id: "brut", look: .money, art: .waves, kicker: "Estimation", big: [money], text: "Brut, sans majoration."))
        }
        pages.append(ticketPage(ending))
        return pages
    }

    // MARK: Début et total

    static func opening(_ f: RetroFigures) -> RetroPage {
        let c: DateComponents = f.calendar.dateComponents([.year, .month], from: f.interval.start)
        let big: [String]
        switch f.kind {
        case .week: big = ["Semaine", "\(f.week)"]
        case .month: big = [DonneesText.capitalized(DonneesText.months[(c.month ?? 1) - 1]), "\(c.year ?? 0)"]
        case .year: big = ["\(c.year ?? 0)"]
        }
        return RetroPage(id: "debut", look: .opening, art: .opening, big: big,
                         text: "\(DonneesText.plural(f.sessions.count, "session", "sessions")).\nOn imprime ton ticket.")
    }

    static func total(_ f: RetroFigures, change: String?, waiting: Int) -> RetroPage {
        var text: String = "En **\(DonneesText.plural(f.mainDays.count, "jour", "jours"))**\(change.map { ", \($0)" } ?? "")."
        let whole: Int = f.mainMinutes / 1440
        if whole >= 2 { text += " Mis bout à bout, ça fait **\(whole) jours et nuits**." }
        if waiting == 1 { text += " 1 session à confirmer n'est pas comptée." }
        if waiting > 1 { text += " \(waiting) sessions à confirmer ne sont pas comptées." }
        return RetroPage(id: "total", look: .total, art: .waves, kicker: f.isWork ? "Tu as bossé" : "Tu as eu cours",
                         big: [hours(f.mainMinutes)], minutes: f.mainMinutes, text: text)
    }

    static func ticketPage(_ ending: String) -> RetroPage { return RetroPage(id: "ticket", look: .ticket, art: .ticket, kicker: ending) }

    // MARK: Partage du temps

    static func share(_ f: RetroFigures) -> RetroPage? {
        let errands: Int = f.facts.sessions
            .filter { $0.activity == .shopping && $0.start >= f.interval.start && $0.start < f.interval.end }.reduce(0) { $0 + f.minutes($1) }
        let list: [(name: String, place: String, minutes: Int)] = [("Taf", "au taf", f.recap.workMinutes), ("Cours", "en cours", f.recap.studyMinutes),
                                                                   ("Courses", "en courses", errands)]
        let all: Int = list.reduce(0) { $0 + $1.minutes }
        if all == 0 { return nil }
        let kept: [(name: String, place: String, minutes: Int)] = list.filter { $0.minutes * 100 >= all }.sorted { $0.minutes > $1.minutes }
        if kept.count < 2 { return nil }
        func percent(_ m: Int) -> String { return DonneesText.glued("\(Int((Double(m) * 100 / Double(all)).rounded())) %") }
        return RetroPage(id: "partage", look: .share, art: .braids(kept.map { Double($0.minutes) }),
                         title: "\(percent(kept[0].minutes)) de tes heures \(kept[0].place)",
                         rows: kept.enumerated().map { RetroRow(id: $0.offset, title: $0.element.name, detail: percent($0.element.minutes),
                                                                value: hours($0.element.minutes)) })
    }

    // MARK: Mois et jours

    /// L'indice du plus grand, nil s'ils sont deux à égalité ou s'il n'y a rien à comparer.
    static func best(_ values: [Int]) -> Int? {
        guard let top = values.max(), top > 0, values.filter({ $0 > 0 }).count >= 2, values.filter({ $0 == top }).count == 1 else { return nil }
        return values.firstIndex(of: top)
    }

    static func months(_ f: RetroFigures) -> RetroPage? {
        let values: [Int] = f.months
        guard let top = best(values) else { return nil }
        let current: Int? = f.interval.contains(f.now) ? f.calendar.component(.month, from: f.now) - 1 : nil
        let quiet: Int? = values.indices.filter { values[$0] > 0 && $0 != current && $0 != top }.min(by: { values[$0] < values[$1] })
        var text: String = "**\(hours(values[top]))** \(f.isWork ? "de taf" : "de cours")."
        if let low = quiet { text += " Le plus calme : **\(DonneesText.months[low])**, \(hours(values[low]))." }
        return RetroPage(id: "mois", look: .month, art: .ridge(values.map { Double($0) }), title: "\(DonneesText.capitalized(DonneesText.months[top])), ton plus gros mois",
                         axis: monthLetters, peak: top, text: text)
    }

    static func weekdays(_ f: RetroFigures) -> RetroPage? {
        let values: [Int] = f.weekdays(of: f.mainSessions)
        guard let top = best(values) else { return nil }
        let quiet: Int? = values.indices.filter { values[$0] > 0 && $0 != top }.min(by: { values[$0] < values[$1] })
        var text: String = "**\(hours(values[top]))** à lui tout seul"
        if let low = quiet { text += ", contre \(hours(values[low])) le \(BilansStats.weekdayNames[low])" }
        return RetroPage(id: "jour", look: .weekday, art: .ridge(values.map { Double($0) }),
                         title: "\(DonneesText.capitalized(BilansStats.weekdayNames[top])), ton plus gros jour", axis: weekdayShort, peak: top, text: text + ".")
    }

    /// La semaine jour par jour, taf et cours ensemble.
    static func weekDays(_ f: RetroFigures) -> RetroPage? {
        let values: [Int] = f.weekdays(of: f.sessions)
        guard let top = best(values) else { return nil }
        return RetroPage(id: "jours", look: .weekday, art: .ridge(values.map { Double($0) }),
                         title: "\(DonneesText.capitalized(BilansStats.weekdayNames[top])), ta plus grosse journée", axis: weekdayShort, peak: top,
                         text: "**\(hours(values[top]))** ce jour-là.")
    }

    // MARK: Devinette

    static func monthRiddle(_ f: RetroFigures) -> RetroPage? {
        return riddle("Ton plus gros mois ?", values: f.months, names: DonneesText.months)
    }

    static func weekdayRiddle(_ f: RetroFigures) -> RetroPage? {
        return riddle("Ton plus gros jour ?", values: f.weekdays(of: f.mainSessions), names: BilansStats.weekdayNames)
    }

    /// Les trois premiers, remis dans l'ordre du calendrier : la réponse n'est pas toujours à la même place.
    private static func riddle(_ question: String, values: [Int], names: [String]) -> RetroPage? {
        guard let top = best(values) else { return nil }
        let first: [Int] = values.indices.filter { values[$0] > 0 }.sorted { values[$0] != values[$1] ? values[$0] > values[$1] : $0 < $1 }
        if first.count < 3 { return nil }
        return RetroPage(id: "devine", look: .riddle, art: .riddle, title: question,
                         choices: first.prefix(3).sorted().map { RetroChoice(title: DonneesText.capitalized(names[$0]), isRight: $0 == top) })
    }

    // MARK: Lieux, duo, heure

    static func places(_ f: RetroFigures) -> RetroPage? {
        var totals: [String: (count: Int, minutes: Int)] = [:]
        for s in f.sessions {
            guard let name = s.placeName, !name.isEmpty else { continue }
            let old: (count: Int, minutes: Int) = totals[name] ?? (0, 0)
            totals[name] = (old.count + 1, old.minutes + f.minutes(s))
        }
        let list: [(key: String, value: (count: Int, minutes: Int))] = totals
            .sorted { $0.value.minutes != $1.value.minutes ? $0.value.minutes > $1.value.minutes : $0.key < $1.key }
        guard let first = list.first, first.value.count >= habitMinimum else { return nil }
        return RetroPage(id: "lieu", look: .place, art: .bloom(first.value.count), title: "\(first.key), encore\u{00A0}toi",
                         rows: list.prefix(maximumRows).enumerated().map { RetroRow(id: $0.offset, title: $0.element.key,
                                                                                    detail: DonneesText.plural($0.element.value.count, "passage", "passages"),
                                                                                    value: hours($0.element.value.minutes)) })
    }

    static func duo(_ f: RetroFigures) -> RetroPage? {
        func days(_ activity: ActivityType) -> Set<Date> {
            return Set(f.sessions.filter { $0.activity == activity }.map { f.calendar.startOfDay(for: $0.start) })
        }
        let both: Int = days(.work).intersection(days(.education)).count
        if both < 2 { return nil }
        return RetroPage(id: "duo", look: .duo, art: .twin, big: [DonneesText.glued("\(both) fois")], title: "Taf et cours le même jour",
                         text: "Deux journées en une.")
    }

    static func rushHour(_ f: RetroFigures) -> RetroPage? {
        let days: Int = f.mainDays.count
        let hours: (minutes: [Int], days: [Int]) = f.hours
        guard days >= habitMinimum, let top = hours.days.max(), top >= habitMinimum else { return nil }
        // À égalité de jours, l'heure la plus remplie.
        let candidates: [Int] = hours.days.indices.filter { hours.days[$0] == top }
        guard let hour = candidates.max(by: { hours.minutes[$0] != hours.minutes[$1] ? hours.minutes[$0] < hours.minutes[$1] : $0 > $1 }) else { return nil }
        let what: String = f.isWork ? "de taf" : "de cours"
        let share: Int = Int((Double(top) * 100 / Double(days)).rounded())
        let text: String = top == days ? "Tous tes jours \(what) passent par là." : "**\(DonneesText.glued("\(share) %"))** de tes jours \(what) passent par là."
        return RetroPage(id: "heure", look: .hour, art: .dial(hours.minutes.map { Double($0) }), title: "\(DonneesText.glued("\(hour) h")), ton heure de pointe",
                         text: text)
    }

    // MARK: Record, coupure, soirs

    static func record(_ f: RetroFigures) -> RetroPage? {
        guard let day = f.recap.longestDay, Set(f.sessions.map { f.calendar.startOfDay(for: $0.start) }).count >= 2 else { return nil }
        let list: [SessionFact] = f.sessions.filter { f.calendar.startOfDay(for: $0.start) == day }
        return RetroPage(id: "record", look: .day, art: .burst(list.count), kicker: DonneesText.capitalized(DonneesText.day(day, calendar: f.calendar)),
                         title: "\(hours(f.recap.longestDayMinutes)) en un seul jour",
                         rows: list.prefix(maximumRows).enumerated().map { (i: Int, s: SessionFact) -> RetroRow in
                             let span: String = "\(Formatting.clock(s.start, calendar: f.calendar)) à \(Formatting.clock(s.end ?? s.start, calendar: f.calendar))"
                             return RetroRow(id: i, title: s.placeName ?? s.activity.title, detail: span, value: hours(f.minutes(s)))
                         })
    }

    /// La plus longue suite de jours sans taf entre deux jours de taf. Pas un mot si un arrêt maladie est dedans.
    static func calm(_ f: RetroFigures) -> RetroPage? {
        let days: [Date] = f.mainDays
        var found: (count: Int, from: Date, to: Date)? = nil
        for (before, after) in zip(days, days.dropFirst()) {
            let count: Int = (f.calendar.dateComponents([.day], from: before, to: after).day ?? 0) - 1
            guard count >= calmMinimum, count > (found?.count ?? 0), let from = f.calendar.date(byAdding: .day, value: 1, to: before),
                  let to = f.calendar.date(byAdding: .day, value: -1, to: after) else { continue }
            found = (count, from, to)
        }
        guard let best = found else { return nil }
        let isSick: Bool = f.facts.leaves.contains(where: { $0.kind == "sick" && $0.startDay <= best.to && $0.endDay >= best.from })
        if isSick { return nil }
        return RetroPage(id: "calme", look: .calm, art: .calm, title: "\(DonneesText.glued("\(best.count) jours")) sans \(f.isWork ? "taf" : "cours")",
                         text: "Du **\(date(best.from, f))** au **\(date(best.to, f))**. Ta plus longue coupure.")
    }

    /// Les soirs après 21 h, ou les matins avant 8 h : ce qui revient le plus.
    static func nights(_ f: RetroFigures) -> RetroPage? {
        var late: [Date: Int] = [:]
        var early: [Date: Int] = [:]
        for s in f.mainSessions {
            guard let end = s.end else { continue }
            let day: Date = f.calendar.startOfDay(for: s.start)
            let finish: Int = Int(end.timeIntervalSince(day) / 60)
            if finish >= 21 * 60 { late[day] = max(late[day] ?? 0, finish) }
            let start: Int = BilansStats.minuteOfDay(s.start, calendar: f.calendar)
            if start < 8 * 60 && start >= 4 * 60 { early[day] = min(early[day] ?? start, start) }
        }
        let place: String = f.isWork ? "au taf" : "en cours"
        if late.count >= habitMinimum, late.count >= early.count, let last = late.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) {
            return RetroPage(id: "soirs", look: .night, art: .night(late.count), title: "\(DonneesText.glued("\(late.count) soirs")) \(place)",
                             text: "Après 21 h. Le plus tard : **\(clock(last.value))**, le\u{00A0}\(date(last.key, f)).")
        }
        if early.count >= habitMinimum, let first = early.min(by: { $0.value != $1.value ? $0.value < $1.value : $0.key < $1.key }) {
            return RetroPage(id: "matins", look: .night, art: .night(early.count), title: "\(DonneesText.glued("\(early.count) matins")) \(place)",
                             text: "Avant 8 h. Le plus tôt : **\(clock(first.value))**, le\u{00A0}\(date(first.key, f)).")
        }
        return nil
    }

    // MARK: Ticket

    static func ticket(_ f: RetroFigures) -> RetroTicket {
        let c: DateComponents = f.calendar.dateComponents([.year, .month], from: f.interval.start)
        let year: Int = c.year ?? 0
        let month: Int = max(1, min(12, c.month ?? 1))
        let what: String = f.isWork ? "de taf" : "de cours"
        let caption: String
        let edge: String
        let code: String
        switch f.kind {
        case .week:
            caption = "\(what), semaine \(f.week)"
            edge = "S\(f.week)"
            code = "\(year)\(two(month))\(two(f.calendar.component(.day, from: f.interval.start)))"
        case .month:
            caption = "\(what), \(DonneesText.months[month - 1]) \(year)"
            edge = DonneesText.capitalized(DonneesText.months[month - 1])
            code = "\(year)\(two(month))"
        case .year:
            caption = "\(what) en \(year)"
            edge = "\(year)"
            code = "\(year)"
        }
        var lines: [RetroLine] = [RetroLine(title: f.isWork ? "Jours de taf" : "Jours de cours", value: "\(f.mainDays.count)")]
        if f.kind == .year, let top = best(f.months) { lines.append(RetroLine(title: "Plus gros mois", value: DonneesText.capitalized(DonneesText.months[top]))) }
        if let top = best(f.weekdays(of: f.kind == .week ? f.sessions : f.mainSessions)) {
            lines.append(RetroLine(title: "Plus gros jour", value: DonneesText.capitalized(BilansStats.weekdayNames[top])))
        }
        if f.isWork && f.recap.studyMinutes > 0 { lines.append(RetroLine(title: "Cours", value: hours(f.recap.studyMinutes))) }
        if f.recap.longestDay != nil { lines.append(RetroLine(title: "Plus longue journée", value: hours(f.recap.longestDayMinutes))) }
        let number: Int = (f.sessions.count * 7919 + f.mainMinutes) % 10_000_000
        let serial: String = "N\u{00A0}\(code) \(padded(f.sessions.count, 4)) \(padded(number, 7))"
        // Dès cent heures, les minutes ne font que rapetisser le grand chiffre.
        let shown: Int = f.mainMinutes >= 6000 ? f.mainMinutes / 60 * 60 : f.mainMinutes
        return RetroTicket(value: hours(shown), caption: caption, facts: Array(lines.prefix(4)), edge: edge, serial: serial,
                           days: f.mainDays.count, sessions: f.sessions.count, pulse: f.pulse)
    }

    // MARK: Écriture

    static func hours(_ minutes: Int) -> String { return DonneesText.glued(ContractHoursText.hours(minutes)) }

    /// « 14 novembre », « 1er mai ».
    private static func date(_ day: Date, _ f: RetroFigures) -> String {
        return DonneesText.day(day, calendar: f.calendar).split(separator: " ").dropFirst().joined(separator: "\u{00A0}")
    }

    /// Minutes depuis le début de la journée, au-delà de minuit comprises : 1470 donne « 00:30 ».
    private static func clock(_ minutes: Int) -> String { return "\(two(minutes / 60 % 24)):\(two(minutes % 60))" }
    private static func two(_ n: Int) -> String { return padded(n, 2) }

    private static func padded(_ n: Int, _ length: Int) -> String {
        let text: String = "\(n)"
        return String(repeating: "0", count: max(0, length - text.count)) + text
    }
}
