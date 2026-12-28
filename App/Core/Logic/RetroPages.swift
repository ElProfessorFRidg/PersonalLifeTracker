import Foundation

// Les pages d'une rétro : une couleur, un rangement des pièces et un seul fait par page. Pur : seules les sessions confirmées comptent.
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
    var look: RetroLook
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
    /// Les lignes se lisent côte à côte, chacune sous sa colonne.
    var isSideBySide: Bool = false
    /// Ce que vaut une pièce, quand ce n'est pas un pour un.
    var unit: String = ""
    /// Une ligne ou deux. Les mots entre ** sont en gras.
    var text: String = ""
    /// Devinette : la bonne réponse est racontée par la page suivante.
    var choices: [RetroChoice] = []
    /// La ville de l'année, à la place des pièces.
    var city: [CityDistrict] = []

    /// Dernière page : le bocal à garder.
    var isJar: Bool {
        if case .jar = art { return true }
        return false
    }

    /// Tout ce que la page dit, sans les marques de gras.
    var spoken: String {
        let lines: [String] = rows.map { [$0.title, $0.detail, $0.value].filter { !$0.isEmpty }.joined(separator: ", ") }
        return ([kicker] + [big.joined(separator: " "), title] + lines + [text.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: CharacterSet(charactersIn: ".")), unit])
            .filter { !$0.isEmpty }.joined(separator: ". ")
    }
}

/// Ce qui se garde et se partage : des heures et des jours, jamais de lieu ni d'argent.
struct RetroJar: Equatable {
    let value: String
    let caption: String
    let facts: [RetroLine]
    let stacks: [RetroStack]
    var theme: RetroTheme = .bocal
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
    /// Minutes de courses de la période.
    let errands: Int
    /// Heures par pièce, la même sur toutes les pages.
    let unit: Int
    let theme: RetroTheme

    init(kind: RetroKind, interval: DateInterval, facts: AppFacts, recap: BLRecap, now: Date, calendar: Calendar) {
        self.kind = kind
        self.interval = interval
        self.facts = facts
        self.now = now
        self.calendar = calendar
        self.recap = recap
        theme = RetroTheme.of(kind, interval, calendar: calendar)
        sessions = BilansStats.tracked(facts, in: interval).filter { kind != .job || $0.activity == .work }
        main = recap.workMinutes > 0 ? .work : .education
        errands = kind == .job ? 0 : facts.sessions.filter { $0.activity == .shopping && $0.start >= interval.start && $0.start < interval.end }
            .reduce(0) { $0 + $1.countedMinutes(base: facts.base, now: now, calendar: calendar) }
        unit = RetroCount.unit([recap.workMinutes, recap.studyMinutes, errands])
    }

    func pieces(_ minutes: Int) -> Int { return RetroCount.pieces(minutes, unit: unit) }

    /// Une colonne par mois ou par jour. Le total des pièces reste celui de la période.
    func stacks(_ values: [Int], _ activity: ActivityType) -> [[RetroStack]] {
        return RetroCount.split(values, total: pieces(values.reduce(0, +))).map { $0 > 0 ? [RetroStack(activity, $0)] : [] }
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
}

enum RetroPages {
    static let maximumRows: Int = 4
    /// Une coupure plus courte n'a rien de spécial.
    static let calmMinimum: Int = 4
    static let habitMinimum: Int = 3
    private static let monthLetters: [String] = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]
    private static let weekdayShort: [String] = ["lun", "mar", "mer", "jeu", "ven", "sam", "dim"]

    /// `change` : la phrase face à la période d'avant. `waiting` : sessions pas encore confirmées, laissées de côté.
    static func all(_ f: RetroFigures, change: String?, waiting: Int, contract: RetroPage?, next: RetroPage?, gross: String?, tips: String? = nil, ending: String) -> [RetroPage] {
        var pages: [RetroPage] = [opening(f), total(f, change: change, waiting: waiting)]
        if let page = contract { pages.append(page) }
        if f.kind == .week {
            if let page = weekDays(f) { pages.append(page) }
            if let page = next { pages.append(page) }
            pages.append(jarPage(f, ending))
            return pages
        }
        if let page = share(f) { pages.append(page) }
        let month: RetroPage? = f.kind == .year ? months(f) : f.kind == .job ? stretch(f) : nil
        let day: RetroPage? = weekdays(f)
        if month != nil, let riddle = f.kind == .job ? stretchRiddle(f) : monthRiddle(f) {
            pages.append(riddle)
        }
        if let page = month { pages.append(page) }
        if !pages.contains(where: { !$0.choices.isEmpty }), day != nil, let riddle = weekdayRiddle(f) { pages.append(riddle) }
        if let page = day { pages.append(page) }
        pages += [places(f), duo(f), rushHour(f), record(f), f.kind == .year ? calm(f) : nil, nights(f), weekends(f)].compactMap { $0 }
        if let money = gross {
            pages.append(RetroPage(id: "brut", look: .money, art: .pile(f.main, f.pieces(f.mainMinutes), isGold: true), kicker: "Estimation", big: [money],
                                   text: tips.map { "Brut, sans les primes. Et **\($0)** de pourboires." } ?? "Brut, sans les primes."))
        } else if let tips = tips {
            pages.append(RetroPage(id: "brut", look: .money, art: .pile(f.main, f.pieces(f.mainMinutes), isGold: true), kicker: "En plus de ta paie", big: [tips], text: "De pourboires."))
        }
        if f.kind == .year, let page = city(f) { pages.append(page) }
        pages.append(jarPage(f, ending))
        return pages
    }

    /// Douze quartiers, un par mois. Sur un seul mois, ce n'est pas une ville.
    static func city(_ f: RetroFigures) -> RetroPage? {
        let districts: [CityDistrict] = CityMonth.districts(facts: f.facts, year: f.interval, now: f.now, calendar: f.calendar)
        if districts.filter({ $0.work + $0.study > 0 }).count < 2 { return nil }
        let built: Int = districts.reduce(0) { $0 + $1.blocks.filter { $0.built > 0 }.count }
        return RetroPage(id: "ville", look: .city, art: .columns([], peak: nil, unfinished: nil, isLeading: true),
                         kicker: "Un jour, un immeuble", title: "Ta ville de \(f.calendar.component(.year, from: f.interval.start))",
                         text: "**\(DonneesText.plural(built, "immeuble", "immeubles"))** sortis de terre.", city: districts)
    }

    // MARK: Début et total

    static func opening(_ f: RetroFigures) -> RetroPage {
        let c: DateComponents = f.calendar.dateComponents([.year, .month], from: f.interval.start)
        let big: [String]
        var count: String = DonneesText.plural(f.sessions.count, "session", "sessions")
        switch f.kind {
        case .week: big = ["Semaine", "\(f.week)"]
        case .month: big = [DonneesText.capitalized(DonneesText.months[(c.month ?? 1) - 1]), "\(c.year ?? 0)"]
        case .year: big = ["\(c.year ?? 0)"]
        case .job:
            big = ["Clap", "de fin"]
            let last: Date = f.calendar.date(byAdding: .day, value: -1, to: f.interval.end) ?? f.interval.end
            count = "Du\u{00A0}\(date(f.interval.start, f)) au\u{00A0}\(date(last, f)), \(count)"
        }
        let activities: [(kind: ActivityType, minutes: Int)] = [(.work, f.recap.workMinutes), (.education, f.recap.studyMinutes), (.shopping, f.errands)]
        return RetroPage(id: "debut", look: .opening, art: .opening(activities.filter { $0.minutes > 0 }.map { $0.kind }), big: big,
                         text: "\(count).\n\(f.theme.promise)")
    }

    static func total(_ f: RetroFigures, change: String?, waiting: Int) -> RetroPage {
        var text: String = "En **\(DonneesText.plural(f.mainDays.count, "jour", "jours"))**\(change.map { ", \($0)" } ?? "")."
        if f.mainMinutes >= 2 * 1440 { text += " Mis bout à bout, ça fait **\(DonneesText.roundDays(f.mainMinutes)) jours et nuits**." }
        if waiting == 1 { text += " 1 session à confirmer n'est pas comptée." }
        if waiting > 1 { text += " \(waiting) sessions à confirmer ne sont pas comptées." }
        return RetroPage(id: "total", look: .total, art: .pile(f.main, f.pieces(f.mainMinutes), isGold: false), kicker: f.isWork ? "Tu as bossé" : "Tu as eu cours",
                         big: [hours(f.mainMinutes)], minutes: f.mainMinutes, unit: unit(f), text: text)
    }

    /// « 1 carré = 15 h ». Rien quand une pièce vaut une heure : elles se comptent.
    private static func unit(_ f: RetroFigures) -> String {
        return f.unit > 1 ? "1\u{00A0}\(f.theme.piece(f.main)) = \(f.unit)\u{00A0}h" : ""
    }

    // MARK: Partage du temps

    static func share(_ f: RetroFigures) -> RetroPage? {
        let list: [(name: String, title: String, activity: ActivityType, minutes: Int)] = [
            ("Taf", "Le taf", .work, f.recap.workMinutes), ("Cours", "Les cours", .education, f.recap.studyMinutes), ("Courses", "Les courses", .shopping, f.errands)]
        let all: Int = list.reduce(0) { $0 + $1.minutes }
        if all == 0 { return nil }
        let kept: [(name: String, title: String, activity: ActivityType, minutes: Int)] = list.filter { $0.minutes * 100 >= all }.sorted { $0.minutes > $1.minutes }
        if kept.count < 2 { return nil }
        func percent(_ m: Int) -> String { return DonneesText.glued("\(Int((Double(m) * 100 / Double(all)).rounded())) %") }
        return RetroPage(id: "partage", look: .share, art: .columns(kept.map { [RetroStack($0.activity, f.pieces($0.minutes))] }, peak: nil, unfinished: nil, isLeading: true),
                         title: "\(kept[0].title), \(percent(kept[0].minutes)) de\u{00A0}tes\u{00A0}heures",
                         rows: kept.enumerated().map { RetroRow(id: $0.offset, title: $0.element.name, detail: percent($0.element.minutes),
                                                                value: hours($0.element.minutes)) }, isSideBySide: true)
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
        return RetroPage(id: "mois", look: .month, art: .columns(f.stacks(values, f.main), peak: top, unfinished: current == top ? nil : current, isLeading: false),
                         kicker: "\(DonneesText.capitalized(DonneesText.months[top])), ton plus gros mois", big: [hours(values[top])], minutes: values[top],
                         axis: monthLetters, peak: top, text: quiet.map { "Le plus calme : **\(DonneesText.months[$0])**, \(hours(values[$0]))." } ?? "")
    }

    /// Un contrat, semaine par semaine ou mois par mois.
    static func stretch(_ f: RetroFigures) -> RetroPage? {
        guard let all = RetroJob.columns(f), let top = best(all.values) else { return nil }
        let quiet: Int? = all.values.indices.filter { all.values[$0] > 0 && $0 != top }.min(by: { all.values[$0] < all.values[$1] })
        let calm: String = quiet.map { "\(all.isMonths ? "Le plus calme" : "La plus calme") : **\(all.names[$0].prefix(1).lowercased() + all.names[$0].dropFirst())**, \(hours(all.values[$0]))." } ?? ""
        return RetroPage(id: "mois", look: .month, art: .columns(f.stacks(all.values, f.main), peak: top, unfinished: nil, isLeading: false),
                         kicker: "\(all.names[top]), \(all.isMonths ? "ton plus gros mois" : "ta plus grosse")", big: [hours(all.values[top])], minutes: all.values[top],
                         axis: all.axis, peak: top, text: calm)
    }

    static func stretchRiddle(_ f: RetroFigures) -> RetroPage? {
        guard let all = RetroJob.columns(f) else { return nil }
        return riddle(f, all.isMonths ? "Ton plus gros mois ?" : "Ta plus grosse semaine ?", values: all.values, names: all.names)
    }

    static func weekdays(_ f: RetroFigures) -> RetroPage? {
        let values: [Int] = f.weekdays(of: f.mainSessions)
        guard let top = best(values) else { return nil }
        let quiet: Int? = values.indices.filter { values[$0] > 0 && $0 != top }.min(by: { values[$0] < values[$1] })
        return RetroPage(id: "jour", look: .weekday, art: .lines(f.stacks(values, f.main), names: weekdayShort, peak: top),
                         kicker: "\(DonneesText.capitalized(BilansStats.weekdayNames[top])), ton plus gros jour", big: [hours(values[top])], minutes: values[top],
                         text: quiet.map { "Contre \(hours(values[$0])) le \(BilansStats.weekdayNames[$0])." } ?? "")
    }

    /// La semaine jour par jour, taf et cours ensemble.
    static func weekDays(_ f: RetroFigures) -> RetroPage? {
        let values: [Int] = f.weekdays(of: f.sessions)
        guard let top = best(values) else { return nil }
        let kinds: [[[RetroStack]]] = [ActivityType.work, .education].map { (kind: ActivityType) -> [[RetroStack]] in
            f.stacks(f.weekdays(of: f.sessions.filter { $0.activity == kind }), kind)
        }
        return RetroPage(id: "jours", look: .weekday, art: .lines(values.indices.map { kinds[0][$0] + kinds[1][$0] }, names: weekdayShort, peak: top),
                         kicker: "\(DonneesText.capitalized(BilansStats.weekdayNames[top])), ta plus grosse journée", big: [hours(values[top])], minutes: values[top])
    }

    // MARK: Devinette

    static func monthRiddle(_ f: RetroFigures) -> RetroPage? {
        return riddle(f, "Ton plus gros mois ?", values: f.months, names: DonneesText.months)
    }

    static func weekdayRiddle(_ f: RetroFigures) -> RetroPage? {
        return riddle(f, "Ton plus gros jour ?", values: f.weekdays(of: f.mainSessions), names: BilansStats.weekdayNames)
    }

    /// Les trois premiers, remis dans l'ordre du calendrier : la réponse n'est pas toujours à la même place.
    private static func riddle(_ f: RetroFigures, _ question: String, values: [Int], names: [String]) -> RetroPage? {
        guard let top = best(values) else { return nil }
        let first: [Int] = values.indices.filter { values[$0] > 0 }.sorted { values[$0] != values[$1] ? values[$0] > values[$1] : $0 < $1 }
        if first.count < 3 { return nil }
        return RetroPage(id: "devine", look: .riddle, art: .crowd(f.main, f.pieces(f.mainMinutes)), title: question,
                         choices: first.prefix(3).sorted().map { RetroChoice(title: DonneesText.capitalized(names[$0]), isRight: $0 == top) })
    }

    // MARK: Lieux, duo, heure

    static func places(_ f: RetroFigures) -> RetroPage? {
        var totals: [String: (count: Int, minutes: Int)] = [:]
        var parts: [String: [ActivityType: Int]] = [:]
        for s in f.sessions {
            guard let name = s.placeName, !name.isEmpty else { continue }
            let old: (count: Int, minutes: Int) = totals[name] ?? (0, 0)
            totals[name] = (old.count + 1, old.minutes + f.minutes(s))
            parts[name, default: [:]][s.activity, default: 0] += f.minutes(s)
        }
        let list: [(key: String, value: (count: Int, minutes: Int))] = totals
            .sorted { $0.value.minutes != $1.value.minutes ? $0.value.minutes > $1.value.minutes : $0.key < $1.key }
        guard let first = list.first, first.value.count >= habitMinimum else { return nil }
        let homes: [[RetroStack]] = list.prefix(maximumRows).map { (item: (key: String, value: (count: Int, minutes: Int))) -> [RetroStack] in
            [ActivityType.work, .education].compactMap { (kind: ActivityType) -> RetroStack? in
                parts[item.key]?[kind].map { RetroStack(kind, f.pieces($0)) }
            }
        }
        return RetroPage(id: "lieu", look: .place, art: .houses(homes), title: "\(first.key), encore\u{00A0}toi",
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
        let group: Int = RetroCount.group(both)
        return RetroPage(id: "duo", look: .duo, art: .pairs((both + group - 1) / group), kicker: "Taf et cours le même jour", big: [DonneesText.glued("\(both) fois")],
                         unit: group > 1 ? "1\u{00A0}duo = \(group)\u{00A0}jours" : "", text: "Deux journées en une.")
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
        let text: String = top == days ? "Tous tes jours \(what) y\u{00A0}passent." : "**\(DonneesText.glued("\(share) %"))** de tes jours \(what) y\u{00A0}passent."
        return RetroPage(id: "heure", look: .hour, art: .dial(f.main, hours.minutes.map { Double($0) }, peak: hour), title: "\(DonneesText.glued("\(hour) h")), ton heure de pointe",
                         text: text)
    }

    // MARK: Record, coupure, soirs

    static func record(_ f: RetroFigures) -> RetroPage? {
        guard let day = f.recap.longestDay, Set(f.sessions.map { f.calendar.startOfDay(for: $0.start) }).count >= 2 else { return nil }
        let list: [SessionFact] = f.sessions.filter { f.calendar.startOfDay(for: $0.start) == day }
        return RetroPage(id: "record", look: .day, art: .tower(list.map { RetroStack($0.activity, Double(f.minutes($0)) / 60) }), kicker: DonneesText.capitalized(DonneesText.day(day, calendar: f.calendar)),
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
        let isDelicate: Bool = f.facts.leaves.contains(where: { $0.isDelicate && $0.startDay <= best.to && $0.endDay >= best.from })
        if isDelicate { return nil }
        return RetroPage(id: "calme", look: .calm, art: .sleepers(f.main, best.count), title: "\(DonneesText.glued("\(best.count) jours")) sans \(f.isWork ? "taf" : "cours")",
                         text: "Du **\(date(best.from, f))** au **\(date(best.to, f))**.\nTa plus longue coupure.")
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
        func art(_ count: Int, isMorning: Bool) -> RetroArt {
            let group: Int = RetroCount.group(count)
            return .evening(f.main, (count + group - 1) / group, isMorning: isMorning)
        }
        func unit(_ count: Int, _ name: String) -> String {
            let group: Int = RetroCount.group(count)
            return group > 1 ? "1\u{00A0}\(f.theme.piece(f.main)) = \(group)\u{00A0}\(name)" : ""
        }
        if late.count >= habitMinimum, late.count >= early.count, let last = late.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) {
            return RetroPage(id: "soirs", look: .night, art: art(late.count, isMorning: false),
                             title: "\(DonneesText.glued("\(late.count) soirs")) \(place)", unit: unit(late.count, "soirs"),
                             text: "Après 21 h. Le plus tard : **\(clock(last.value))**, le\u{00A0}\(date(last.key, f)).")
        }
        if early.count >= habitMinimum, let first = early.min(by: { $0.value != $1.value ? $0.value < $1.value : $0.key < $1.key }) {
            return RetroPage(id: "matins", look: .morning, art: art(early.count, isMorning: true),
                             title: "\(DonneesText.glued("\(early.count) matins")) \(place)", unit: unit(early.count, "matins"),
                             text: "Avant 8 h. Le plus tôt : **\(clock(first.value))**, le\u{00A0}\(date(first.key, f)).")
        }
        return nil
    }

    /// Une pièce par samedi et par dimanche au taf, et ce qu'il reste de repos. Rien sans un seul week-end travaillé.
    static func weekends(_ f: RetroFigures) -> RetroPage? {
        guard f.isWork, let first = f.facts.confirmed.sessions.first?.start else { return nil }
        // Avant la première session, et à partir d'aujourd'hui, rien n'est connu.
        let from: Date = max(f.interval.start, f.calendar.startOfDay(for: first))
        let to: Date = min(f.interval.end, f.calendar.startOfDay(for: f.now))
        let days: [Habitudes.Day] = from < to ? Habitudes.days(facts: f.facts, sessions: f.sessions, from: from, to: to, now: f.now, calendar: f.calendar) : []
        func part(_ weekday: Int) -> Part {
            var part: Part = Part()
            for day in days where day.weekday == weekday && day.kind != .unknown { part.add(day.kind.hasWork) }
            return part
        }
        let parts: [Part] = [part(7), part(1)]
        guard parts.allSatisfy({ $0.total >= habitMinimum }), parts[0].count + parts[1].count > 0 else { return nil }
        let top: Int = parts[1].percent > parts[0].percent ? 1 : 0
        func title(_ i: Int) -> String {
            let name: String = i == 0 ? "samedi" : "dimanche"
            // Sur un mois, « 3 samedis sur 4 » parle mieux que « 75 % ».
            if f.kind == .year { return "\(DonneesText.glued("\(parts[i].percent) %")) de tes \(name)s" }
            return "\(DonneesText.glued(DonneesText.plural(parts[i].count, name, name + "s"))) sur\u{00A0}\(parts[i].total)"
        }
        let rests: Int = days.filter { $0.kind == .rest }.count
        let group: Int = RetroCount.group(parts[0].count + parts[1].count)
        let other: String = parts[1 - top].count == 0 ? "Et aucun \(top == 0 ? "dimanche" : "samedi")." : "Et **\(title(1 - top))**."
        return RetroPage(id: "weekend", look: .weekend, art: .lines(parts.map { $0.count == 0 ? [] : [RetroStack(.work, ($0.count + group - 1) / group)] }, names: ["sam", "dim"], peak: top),
                         title: "\(title(top)) au\u{00A0}taf", unit: group > 1 ? "1\u{00A0}\(f.theme.piece(.work)) = \(group)\u{00A0}jours" : "",
                         text: "\(other)\(rests >= 2 ? "\nT'as eu **\(DonneesText.glued("\(rests) jours")) de repos**, sans taf ni cours." : "")")
    }

    // MARK: Bocal

    private static func jarPage(_ f: RetroFigures, _ ending: String) -> RetroPage {
        return RetroPage(id: "bocal", look: .jar, art: .jar(jar(f).stacks), kicker: ending)
    }

    /// Le taf et les cours de la période : l'étiquette dit le compte de tout ce qui est dedans.
    static func jar(_ f: RetroFigures) -> RetroJar {
        let c: DateComponents = f.calendar.dateComponents([.year, .month], from: f.interval.start)
        let year: Int = c.year ?? 0
        let hasBoth: Bool = f.recap.workMinutes > 0 && f.recap.studyMinutes > 0
        let what: String = hasBoth ? "de taf et de cours" : f.isWork ? "de taf" : "de cours"
        let caption: String
        switch f.kind {
        case .week: caption = "\(what), semaine \(f.week)"
        case .month: caption = "\(what), \(DonneesText.months[max(0, min(11, (c.month ?? 1) - 1))]) \(year)"
        case .year: caption = "\(what) en \(year)"
        case .job: caption = "\(what) en \(RetroJob.span(f.interval, calendar: f.calendar))"
        }
        var lines: [RetroLine] = hasBoth ? [RetroLine(title: "Taf", value: round(f.recap.workMinutes)), RetroLine(title: "Cours", value: round(f.recap.studyMinutes))]
                                         : [RetroLine(title: f.isWork ? "Jours de taf" : "Jours de cours", value: "\(f.mainDays.count)")]
        if f.kind == .year, let top = best(f.months) { lines.append(RetroLine(title: "Plus gros mois", value: DonneesText.capitalized(DonneesText.months[top]))) }
        if let top = best(f.weekdays(of: f.kind == .week ? f.sessions : f.mainSessions)) {
            lines.append(RetroLine(title: "Plus gros jour", value: DonneesText.capitalized(BilansStats.weekdayNames[top])))
        }
        if f.recap.longestDay != nil { lines.append(RetroLine(title: "Plus longue journée", value: hours(f.recap.longestDayMinutes))) }
        let stacks: [RetroStack] = [RetroStack(.work, f.pieces(f.recap.workMinutes)), RetroStack(.education, f.pieces(f.recap.studyMinutes))]
        return RetroJar(value: round(f.recap.workMinutes + f.recap.studyMinutes), caption: caption, facts: Array(lines.prefix(4)), stacks: stacks.filter { $0.count > 0 }, theme: f.theme)
    }

    /// Dès cent heures, les minutes ne font que rapetisser le grand chiffre.
    private static func round(_ minutes: Int) -> String { return hours(minutes >= 6000 ? minutes / 60 * 60 : minutes) }

    // MARK: Écriture

    /// « 9 h 30 », « 1 527 h ».
    static func hours(_ minutes: Int) -> String {
        let text: String = DonneesText.glued(ContractHoursText.hours(minutes))
        let thousands: Int = minutes / 60_000
        return thousands > 0 ? "\(thousands)\u{00A0}" + text.dropFirst("\(thousands)".count) : text
    }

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
