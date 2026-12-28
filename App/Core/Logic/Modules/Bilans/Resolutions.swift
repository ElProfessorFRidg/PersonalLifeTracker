import Foundation

/// Une résolution : ce qu'elle compte, et la limite que tu t'es donnée.
struct Resolution: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable {
        case sundays, freeWeekends, weeklyHours, lateEnds, revision, own
    }

    var id: String = UUID().uuidString
    var kind: Kind
    /// Un nombre par semaine ou par mois. Des heures pour `weeklyHours` et `revision`.
    var target: Int
    /// Seulement pour `own` : « Sport ».
    var name: String = ""
    var start: Date
    /// Seulement pour `own` : chaque fois où c'est fait.
    var marks: [Date] = []
}

struct ResolutionsData: Codable, Equatable {
    var items: [Resolution] = []

    private static let file: JSONFileStore<ResolutionsData> = JSONFileStore<ResolutionsData>(fileName: "module_resolutions.json")

    static func load() -> ResolutionsData { return file.load(defaultValue: ResolutionsData()) }
    func save() { ResolutionsData.file.save(self) }
}

/// Une semaine ou un mois d'une résolution.
struct ResolutionPeriod: Equatable {
    enum State: Equatable { case held, missed, running, ahead, off }
    let interval: DateInterval
    let value: Int
    /// Ce que le planning ajoute d'ici la fin.
    let planned: Int
    let state: State
}

/// Une ampoule de la guirlande : un mois.
struct ResolutionBulb: Equatable, Identifiable {
    enum Light: Equatable { case lit, half, dark, running, ahead, off }
    let id: Int
    let light: Light
    let held: Int
    let closed: Int
}

/// Module resolutions : tenues ou pas, d'après les vraies heures et le planning. Pur.
enum Resolutions {
    static let moduleID: String = "resolutions"

    // MARK: Ce qui s'est passé

    /// Lu une fois, compté autant de fois qu'il faut.
    struct Past {
        var worked: Set<Date> = []
        var planned: Set<Date> = []
        var workMinutes: [Date: Int] = [:]
        var plannedMinutes: [Date: Int] = [:]
        var revision: [Date: Int] = [:]
        var lateDays: [Date] = []
        /// Les jours commencés par une fin de nuit au taf.
        var nightEnds: Set<Date> = []

        init(facts: AppFacts, now: Date, calendar: Calendar) {
            for session in facts.sessions {
                let day: Date = calendar.startOfDay(for: session.start)
                if session.activity == .work {
                    worked.insert(day)
                    nightEnds.formUnion(Habitudes.days(from: session.start, to: session.end ?? session.start, calendar: calendar).subtracting([day]))
                    workMinutes[day, default: 0] += session.countedMinutes(base: facts.base, now: now, calendar: calendar)
                } else if session.activity == .personal, session.note.range(of: "revision", options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                    revision[day, default: 0] += session.countedMinutes(base: .exact, now: now, calendar: calendar)
                }
            }
            let shifts: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.activity == .work }
            for shift in shifts where shift.start > now {
                let day: Date = calendar.startOfDay(for: shift.start)
                planned.insert(day)
                nightEnds.formUnion(Habitudes.days(from: shift.start, to: shift.end, calendar: calendar).subtracting([day]))
                plannedMinutes[day, default: 0] += shift.minutes
            }
            // Un créneau par jour suffit : chercher dans tout le planning à chaque session serait lent.
            var byDay: [Date: [ShiftFact]] = [:]
            for shift in shifts where shift.start <= now { byDay[calendar.startOfDay(for: shift.start), default: []].append(shift) }
            for session in facts.sessions where session.activity == .work && session.end != nil {
                let day: Date = calendar.startOfDay(for: session.start)
                if ContratWork.overrunMinutes(session, shifts: byDay[day] ?? []) != nil { lateDays.append(day) }
            }
        }
    }

    // MARK: Compter

    static func isWeekly(_ kind: Resolution.Kind) -> Bool {
        switch kind {
        case .weeklyHours, .revision, .own: return true
        case .sundays, .freeWeekends, .lateEnds: return false
        }
    }

    /// « Au plus » : tenue tant que ça ne dépasse pas. Sinon, tenue dès que c'est atteint.
    static func isLimit(_ kind: Resolution.Kind) -> Bool { return kind == .sundays || kind == .weeklyHours || kind == .lateEnds }

    /// Prise mi-décembre ou après, elle commence au 1er janvier.
    static func startDay(now: Date, calendar: Calendar) -> Date {
        let parts: DateComponents = calendar.dateComponents([.year, .month, .day], from: now)
        let today: Date = calendar.startOfDay(for: now)
        guard parts.month == 12, let day = parts.day, day >= 15, let year = parts.year else { return today }
        return calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? today
    }

    private static func sum(_ days: [Date: Int], in interval: DateInterval) -> Int {
        return days.reduce(0) { (total: Int, one: (key: Date, value: Int)) -> Int in one.key >= interval.start && one.key < interval.end ? total + one.value : total }
    }

    private static func sundays(_ days: Set<Date>, in interval: DateInterval, calendar: Calendar) -> Int {
        return days.filter { $0 >= interval.start && $0 < interval.end && calendar.component(.weekday, from: $0) == 1 }.count
    }

    /// Les samedis du mois dont le week-end est libre : finis, et encore à venir.
    private static func weekends(_ past: Past, in interval: DateInterval, now: Date, calendar: Calendar) -> (done: Int, ahead: Int) {
        let today: Date = calendar.startOfDay(for: now)
        var done: Int = 0
        var ahead: Int = 0
        var day: Date = interval.start
        let busy: Set<Date> = past.worked.union(past.planned).union(past.nightEnds)
        while day < interval.end {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            if calendar.component(.weekday, from: day) == 7 {
                if !busy.contains(day) && !busy.contains(next) {
                    if next < today { done += 1 } else { ahead += 1 }
                }
            }
            day = next
        }
        return (done, ahead)
    }

    /// `minutes` : ce qui se compte en heures reste en minutes, la limite aussi.
    static func limit(_ one: Resolution) -> Int { return one.kind == .weeklyHours || one.kind == .revision ? one.target * 60 : one.target }

    static func period(_ one: Resolution, _ whole: DateInterval, past: Past, now: Date, calendar: Calendar) -> ResolutionPeriod {
        if whole.end <= one.start { return ResolutionPeriod(interval: whole, value: 0, planned: 0, state: .off) }
        let interval: DateInterval = DateInterval(start: max(whole.start, one.start), end: whole.end)
        var value: Int = 0
        var planned: Int = 0
        switch one.kind {
        case .sundays:
            value = sundays(past.worked, in: interval, calendar: calendar)
            planned = sundays(past.planned.subtracting(past.worked), in: interval, calendar: calendar)
        case .freeWeekends:
            let found: (done: Int, ahead: Int) = weekends(past, in: interval, now: now, calendar: calendar)
            value = found.done
            planned = found.ahead
        case .weeklyHours:
            value = sum(past.workMinutes, in: interval)
            planned = sum(past.plannedMinutes, in: interval)
        case .lateEnds: value = past.lateDays.filter { $0 >= interval.start && $0 < interval.end }.count
        case .revision: value = sum(past.revision, in: interval)
        case .own: value = one.marks.filter { $0 >= interval.start && $0 < interval.end }.count
        }
        return ResolutionPeriod(interval: whole, value: value, planned: planned,
                                state: state(one, value: value, planned: planned, whole: whole, now: now))
    }

    private static func state(_ one: Resolution, value: Int, planned: Int, whole: DateInterval, now: Date) -> ResolutionPeriod.State {
        if max(whole.start, one.start) > now { return .ahead }
        let limit: Int = Resolutions.limit(one)
        let isOver: Bool = whole.end <= now
        if isLimit(one.kind) { return value > limit ? .missed : (isOver ? .held : .running) }
        if value >= limit { return .held }
        // Prise en cours de route : une période entamée ne compte pas contre toi.
        let isPartial: Bool = one.start > whole.start
        if isOver { return isPartial ? .off : .missed }
        if one.kind == .freeWeekends && value + planned < limit && !isPartial { return .missed }
        return .running
    }

    static func current(_ one: Resolution, past: Past, now: Date, calendar: Calendar) -> ResolutionPeriod {
        let date: Date = max(now, one.start)
        let whole: DateInterval = isWeekly(one.kind) ? FactPeriods.week(date, calendar: calendar) : FactPeriods.month(date, calendar: calendar)
        return period(one, whole, past: past, now: now, calendar: calendar)
    }

    /// L'année montrée : celle d'aujourd'hui, ou celle qui arrive tant que rien n'a commencé.
    static func year(_ items: [Resolution], now: Date, calendar: Calendar) -> Int {
        let first: Date = items.map { $0.start }.min() ?? now
        return calendar.component(.year, from: max(first, now))
    }

    /// Douze ampoules. Une semaine compte dans le mois de son jeudi, comme les numéros de semaine.
    static func bulbs(_ one: Resolution, year: Int, past: Past, now: Date, calendar: Calendar) -> [ResolutionBulb] {
        return (1...12).compactMap { (month: Int) -> ResolutionBulb? in
            guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return nil }
            let whole: DateInterval = FactPeriods.month(first, calendar: calendar)
            var parts: [ResolutionPeriod] = []
            if isWeekly(one.kind) {
                var monday: Date = PlanningRules.weekStart(for: first, calendar: calendar)
                while monday < whole.end {
                    if let thursday = calendar.date(byAdding: .day, value: 3, to: monday), thursday >= whole.start, thursday < whole.end {
                        parts.append(period(one, FactPeriods.week(monday, calendar: calendar), past: past, now: now, calendar: calendar))
                    }
                    monday = PlanningRules.shiftWeek(monday, by: 1, calendar: calendar)
                }
            } else {
                parts = [period(one, whole, past: past, now: now, calendar: calendar)]
            }
            return bulb(month, parts)
        }
    }

    private static func bulb(_ month: Int, _ parts: [ResolutionPeriod]) -> ResolutionBulb {
        let held: Int = parts.filter { $0.state == .held }.count
        let missed: Int = parts.filter { $0.state == .missed }.count
        let light: ResolutionBulb.Light
        if parts.contains(where: { $0.state == .running }) || (held + missed > 0 && parts.contains { $0.state == .ahead }) {
            light = .running
        } else if held + missed == 0 {
            light = parts.contains { $0.state == .ahead } ? .ahead : .off
        } else {
            light = missed == 0 ? .lit : (held * 2 >= held + missed ? .half : .dark)
        }
        return ResolutionBulb(id: month, light: light, held: held, closed: held + missed)
    }

    // MARK: Dire

    static func title(_ one: Resolution) -> String {
        switch one.kind {
        case .sundays: return one.target == 0 ? "Aucun dimanche de taf" : "\(DonneesText.plural(one.target, "dimanche", "dimanches")) de taf au plus"
        case .freeWeekends: return DonneesText.plural(one.target, "week-end libre", "week-ends libres")
        case .weeklyHours: return "\(one.target) h de taf au plus"
        case .lateEnds: return one.target == 0 ? "Finir à l'heure" : "\(DonneesText.plural(one.target, "fin", "fins")) en retard au plus"
        case .revision: return "\(one.target) h de révision"
        case .own: return "\(one.name), \(one.target) fois"
        }
    }

    static func rhythm(_ kind: Resolution.Kind) -> String { return isWeekly(kind) ? "par semaine" : "par mois" }

    static func symbol(_ kind: Resolution.Kind) -> String {
        switch kind {
        case .sundays: return "sun.max.fill"
        case .freeWeekends: return "beach.umbrella.fill"
        case .weeklyHours: return "gauge.with.needle"
        case .lateEnds: return "door.left.hand.open"
        case .revision: return "book.fill"
        case .own: return "star.fill"
        }
    }

    private static func amount(_ value: Int, _ kind: Resolution.Kind) -> String {
        return kind == .weeklyHours || kind == .revision ? Formatting.duration(minutes: value) : "\(value)"
    }

    /// « 1 sur 2 ce mois-ci », « Tenu cette semaine ».
    static func status(_ one: Resolution, _ period: ResolutionPeriod, now: Date, calendar: Calendar) -> String {
        let when: String = isWeekly(one.kind) ? "cette semaine" : "ce mois-ci"
        let count: String = "\(amount(period.value, one.kind)) sur \(amount(limit(one), one.kind)) \(when)"
        switch period.state {
        case .ahead: return "Commence le \(DonneesText.ordinal(Formatting.formatter("d MMMM", calendar: calendar).string(from: max(one.start, period.interval.start))))"
        case .missed: return isLimit(one.kind) ? "\(count), c'est au-dessus" : "Plus possible \(when)"
        case .held: return "\(count), tenu"
        case .running, .off: return limit(one) == 0 ? "Rien \(when)" : count
        }
    }

    /// Le planning en met trop : dit avant, quand ça se discute encore.
    static func warning(_ one: Resolution, _ period: ResolutionPeriod) -> String? {
        guard period.state == .running || period.state == .ahead, isLimit(one.kind), period.planned > 0, period.value + period.planned > limit(one) else { return nil }
        let total: Int = period.value + period.planned
        switch one.kind {
        case .sundays: return "Ton planning en fait \(total)"
        case .weeklyHours: return "Ton planning monte à \(Formatting.duration(minutes: total))"
        default: return nil
        }
    }

    /// « 2 sur 3 » résolutions encore debout.
    static func standing(_ data: ResolutionsData, past: Past, now: Date, calendar: Calendar) -> Int {
        return data.items.filter { current($0, past: past, now: now, calendar: calendar).state != .missed }.count
    }

    // MARK: Proposer

    /// Une limite tirée des trois derniers mois : un cran de mieux que ce que tu fais, jamais un mur.
    struct Offer: Equatable, Identifiable {
        let kind: Resolution.Kind
        let target: Int
        /// « 3 par mois en ce moment ». Nil : rien de mesuré.
        let basis: String?
        var id: String { return kind.rawValue }
    }

    static func offers(facts: AppFacts, past: Past, now: Date, calendar: Calendar) -> [Offer] {
        let months: [DateInterval] = (1...3).map { FactPeriods.month(now, calendar: calendar, offset: -$0) }.filter { (one: DateInterval) -> Bool in
            past.worked.contains { $0 >= one.start && $0 < one.end }
        }
        func average(_ values: [Int]) -> Int? { return values.isEmpty ? nil : Int((Double(values.reduce(0, +)) / Double(values.count)).rounded()) }
        let sunday: Int? = average(months.map { sundays(past.worked, in: $0, calendar: calendar) })
        let free: Int? = average(months.map { weekends(past, in: $0, now: now, calendar: calendar).done })
        let late: Int? = average(months.map { (one: DateInterval) -> Int in past.lateDays.filter { $0 >= one.start && $0 < one.end }.count })
        let weekly: Int? = facts.weekContract(on: now, calendar: calendar).flatMap { $0.weeklyHours > 0 ? Int($0.weeklyHours.rounded()) : nil }
        var result: [Offer] = []
        if let sunday = sunday, sunday > 0 { result.append(Offer(kind: .sundays, target: sunday - 1, basis: "\(sunday) par mois en ce moment")) }
        if let free = free, free < 4 { result.append(Offer(kind: .freeWeekends, target: free + 1, basis: free == 0 ? "Aucun en ce moment" : "\(free) par mois en ce moment")) }
        if let late = late, late > 0 { result.append(Offer(kind: .lateEnds, target: late / 2, basis: "\(late) par mois en ce moment")) }
        if let weekly = weekly { result.append(Offer(kind: .weeklyHours, target: weekly, basis: "Ton contrat")) }
        let known: Set<Resolution.Kind> = Set(result.map { $0.kind })
        let rest: [Offer] = [Offer(kind: .freeWeekends, target: 1, basis: nil), Offer(kind: .sundays, target: 2, basis: nil), Offer(kind: .revision, target: 4, basis: nil),
                             Offer(kind: .weeklyHours, target: 35, basis: nil), Offer(kind: .lateEnds, target: 2, basis: nil)]
        return result + rest.filter { !known.contains($0.kind) }
    }

    static func range(_ kind: Resolution.Kind) -> ClosedRange<Int> {
        switch kind {
        case .sundays: return 0...5
        case .freeWeekends: return 1...4
        case .weeklyHours: return 5...48
        case .lateEnds: return 0...20
        case .revision: return 1...30
        case .own: return 1...7
        }
    }

    // MARK: Lire et ranger

    /// « Résolution : 2 dimanches par mois », « résolution sport 3 fois par semaine ».
    static func read(_ line: String, now: Date, calendar: Calendar) -> Resolution? {
        if line.contains("?") || line.count > 100 { return nil }
        var words: [String] = DonneesText.words(line)
        while let first = words.first, ["ma", "mon", "une", "nouvelle", "bonne", "je", "prends", "note", "ajoute"].contains(first) { words.removeFirst() }
        guard let first = words.first, first == "resolution" || first == "resolutions" else { return nil }
        words.removeFirst()
        if words.isEmpty { return nil }
        let numbers: [String: Int] = ["un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "aucun": 0, "zero": 0]
        let text: String = " " + words.joined(separator: " ") + " "
        let number: Int? = words.lazy.compactMap { (word: String) -> Int? in Int(word) ?? numbers[word] ?? Int(word.replacingOccurrences(of: "h", with: "")) }.first
        let start: Date = startDay(now: now, calendar: calendar)
        func made(_ kind: Resolution.Kind, _ target: Int) -> Resolution {
            return Resolution(kind: kind, target: min(max(target, range(kind).lowerBound), range(kind).upperBound), start: start)
        }
        if DonneesText.hasStem(words, ["dimanche"]) { return made(.sundays, number ?? (text.contains(" pas ") || text.contains(" plus de ") ? 0 : 2)) }
        if text.contains(" week end") || DonneesText.hasStem(words, ["weekend"]) { return made(.freeWeekends, number ?? 1) }
        if DonneesText.hasStem(words, ["revis"]), !words.contains("fois") { return made(.revision, number ?? 4) }
        if text.contains(" finir a l heure ") || text.contains(" partir a l heure ") { return made(.lateEnds, 0) }
        if DonneesText.hasStem(words, ["taf", "boulot", "travail", "bosse"]), let hours = number, hours >= 5 { return made(.weeklyHours, hours) }
        let small: Set<String> = ["fois", "par", "semaine", "chaque", "de", "du", "faire", "au", "moins", "mois", "la", "le", "et", "les", "des", "x"]
        let raw: [String] = line.components(separatedBy: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":,.!"))).filter { !$0.isEmpty }
        func isLink(_ word: String) -> Bool {
            let plain: String = DonneesText.words(word).joined()
            return plain.isEmpty || plain.hasPrefix("resolution") || small.contains(plain) || Int(plain) != nil || numbers[plain] != nil
        }
        // Les petits mots tombent aux deux bouts, pas au milieu : « boire de l'eau ».
        let kept: [String] = Array(raw.drop(while: isLink).reversed().drop(while: isLink).reversed())
        if kept.isEmpty { return nil }
        var own: Resolution = made(.own, number ?? 1)
        own.name = DonneesText.capitalized(kept.joined(separator: " "))
        return own
    }

    /// La même est remplacée, pas doublée.
    static func added(_ one: Resolution, to data: ResolutionsData) -> ResolutionsData {
        var next: ResolutionsData = data
        func isSame(_ old: Resolution) -> Bool { return old.kind == one.kind && DonneesText.fold(old.name) == DonneesText.fold(one.name) }
        if let index = next.items.firstIndex(where: isSame) {
            next.items[index].target = one.target
        } else {
            next.items.append(one)
        }
        return next
    }

    static func marked(_ id: String, now: Date, in data: ResolutionsData) -> ResolutionsData {
        var next: ResolutionsData = data
        if let index = next.items.firstIndex(where: { $0.id == id }) { next.items[index].marks.append(now) }
        return next
    }

    // MARK: Demande-moi, Accueil

    static func answer(_ words: [String], data: ResolutionsData, facts: AppFacts, now: Date, calendar: Calendar) -> String? {
        guard DonneesText.hasStem(words, ["resolution"]) else { return nil }
        if data.items.isEmpty { return "Aucune pour l'instant. Écris « résolution sport 2 fois par semaine »." }
        let past: Past = Past(facts: facts, now: now, calendar: calendar)
        return data.items.map { (one: Resolution) -> String in
            let said: String = status(one, current(one, past: past, now: now, calendar: calendar), now: now, calendar: calendar)
            return "\(title(one)) : \(said.prefix(1).lowercased() + said.dropFirst())"
        }.joined(separator: "\n")
    }

    /// Le planning va la faire tomber, puis le mois qui vient d'être tenu, puis ce qui manque avant dimanche soir.
    static func nudge(_ data: ResolutionsData, facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        if data.items.isEmpty { return nil }
        let past: Past = Past(facts: facts, now: now, calendar: calendar)
        for one in data.items {
            let period: ResolutionPeriod = current(one, past: past, now: now, calendar: calendar)
            guard let text = warning(one, period) else { continue }
            return ModuleNudge(id: "resolutions-\(one.id)-\(Int(period.interval.start.timeIntervalSince1970))", moduleID: moduleID, priority: 56, symbol: symbol(one.kind),
                               tone: .accent, title: title(one), message: text)
        }
        return monthHeld(data, past: past, now: now, calendar: calendar) ?? weekShort(data, past: past, now: now, calendar: calendar)
    }

    /// Les trois premiers jours du mois : l'ampoule d'avant vient de s'allumer.
    private static func monthHeld(_ data: ResolutionsData, past: Past, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard calendar.component(.day, from: now) <= 3, let last = calendar.date(byAdding: .month, value: -1, to: FactPeriods.month(now, calendar: calendar).start) else { return nil }
        let month: Int = calendar.component(.month, from: last)
        let held: [Resolution] = data.items.filter { (one: Resolution) -> Bool in
            bulbs(one, year: calendar.component(.year, from: last), past: past, now: now, calendar: calendar).contains { $0.id == month && $0.light == .lit }
        }
        guard let first = held.first else { return nil }
        let name: String = DonneesText.capitalized(DonneesText.months[month - 1])
        return ModuleNudge(id: "resolutions-held-\(Int(last.timeIntervalSince1970))", moduleID: moduleID, priority: 48, symbol: "lightbulb.fill", tone: .accent, title: "\(name) tenu",
                           message: held.count == data.items.count && held.count > 1 ? "Toutes tes résolutions" : title(first))
    }

    /// Samedi et dimanche seulement : avant, il reste toute la semaine.
    private static func weekShort(_ data: ResolutionsData, past: Past, now: Date, calendar: Calendar) -> ModuleNudge? {
        guard [1, 7].contains(calendar.component(.weekday, from: now)) else { return nil }
        for one in data.items where one.kind == .own || one.kind == .revision {
            let period: ResolutionPeriod = current(one, past: past, now: now, calendar: calendar)
            let left: Int = limit(one) - period.value
            // Rien fait du tout : la rappeler le dimanche ferait plus de mal que de bien.
            guard period.state == .running, period.value > 0, left > 0 else { continue }
            return ModuleNudge(id: "resolutions-left-\(one.id)-\(Int(period.interval.start.timeIntervalSince1970))", moduleID: moduleID, priority: 46, symbol: symbol(one.kind), tone: .accent,
                               title: one.kind == .own ? one.name : title(one), message: one.kind == .own ? "Encore \(left) fois avant lundi" : "Encore \(Formatting.duration(minutes: left)) avant lundi")
        }
        return nil
    }
}
