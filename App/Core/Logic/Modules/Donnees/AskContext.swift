import Foundation

/// Questions qui ont leur propre réponse : ce qui reste, une moyenne, un jour libre, un taux. Pur.
struct AskContext {
    let words: [String]
    let folded: String
    let facts: AppFacts
    /// Avec les créneaux posés un jour de congé : le contrat les compte à sa façon.
    var whole: AppFacts? = nil
    let now: Date
    let calendar: Calendar

    private var today: Date { return calendar.startOfDay(for: now) }

    static func namesPlanning(_ words: [String]) -> Bool { return words.contains("planning") || words.contains("horaires") }

    /// « je vais », « prévu », « il me reste » : la question porte sur la suite.
    /// « Mon salaire de janvier », dit en janvier : le mois entier, planning compris. « J'ai gagné » reste au passé.
    static func namesWholeMonth(_ words: [String], now: Date, calendar: Calendar) -> Bool {
        guard words.contains(ModuleCatalog.normalize(DonneesText.months[calendar.component(.month, from: now) - 1])), !words.contains("ai"), !DonneesText.hasStem(words, ["gagne", "touche", "deja"]) else { return false }
        return DonneesText.hasStem(words, ["salaire", "paie", "paye", "net", "brut"])
    }

    static func isAhead(_ words: [String]) -> Bool {
        return words.contains("vais") || DonneesText.hasStem(words, ["prevu", "reste", "prochain"])
    }

    /// « je bosse quand », « combien j'ai gagné » : une question, pas le nom d'un écran.
    static func isQuestion(_ text: String) -> Bool {
        if AskRules.suggestions.contains(text) { return true }
        let words: [String] = DonneesText.words(text)
        if words.count >= 2 && text.contains("?") { return true }
        let marks: Set<String> = ["je", "j", "combien", "quand", "quel", "quelle", "quels"]
        return words.count >= 2 && words.contains { marks.contains($0) }
    }

    // MARK: Jours et périodes nommés

    private static let named: [(String, Int, Int)] = [("reveillon de noel", 12, 24), ("reveillon du nouvel an", 12, 31), ("reveillon du jour de l an", 12, 31), ("reveillon du 31", 12, 31), ("reveillon du 24", 12, 24), ("noel", 12, 25), ("saint sylvestre", 12, 31), ("nouvel an", 12, 31), ("jour de l an", 1, 1),
                                                     ("14 juillet", 7, 14), ("toussaint", 11, 1), ("assomption", 8, 15), ("armistice", 11, 11), ("fete nationale", 7, 14),
                                                     ("saint valentin", 2, 14), ("st valentin", 2, 14), ("halloween", 10, 31), ("fete de la musique", 6, 21)]

    static func namesDay(_ text: String) -> Bool { return text.contains(" reveillon ") || named.contains { text.contains(" \($0.0) ") } || moving.contains { text.contains(" \($0.0) ") } }

    /// Les fêtes qui bougent, comptées depuis Pâques.
    private static let moving: [(String, Int)] = [("lundi de paques", 1), ("paques", 0), ("ascension", 39), ("pentecote", 50)]

    /// « à Noël », « le 26 », « le 30 décembre ». Le jour le plus proche, devant ou derrière.
    static func namedDay(_ words: [String], now: Date, calendar: Calendar, future: Bool) -> Date? {
        let text: String = " " + words.joined(separator: " ") + " "
        for item in named where text.contains(" \(item.0) ") { return nearest(day: item.2, month: item.1, now: now, calendar: calendar, future: future) }
        // « Je bosse au réveillon ? » : le premier des deux.
        if text.contains(" reveillon ") {
            let both: [Date] = [24, 31].compactMap { nearest(day: $0, month: 12, now: now, calendar: calendar, future: future) }
            return future ? both.min() : both.max()
        }
        if let offset = AskContext.moving.first(where: { text.contains(" \($0.0) ") })?.1 {
            let today: Date = calendar.startOfDay(for: now)
            let year: Int = calendar.component(.year, from: now)
            let days: [Date] = (-1...1).compactMap { calendar.date(byAdding: .day, value: offset, to: SchoolCalendarRules.easterSunday(year: year + $0, calendar: calendar)) }
            return future ? days.first { $0 >= today } : days.last { $0 <= today }
        }
        for (index, word) in words.enumerated() {
            let digits: String = word.hasSuffix("er") ? String(word.dropLast(2)) : word
            guard let day = Int(digits), (1...31).contains(day) else { continue }
            let next: String? = index + 1 < words.count ? words[index + 1] : nil
            // « samedi 10 h 19 h » : 10 est une heure, pas le 10 du mois.
            if next == "h" || next?.hasPrefix("heure") == true { continue }
            if let month = next.flatMap({ (w: String) -> Int? in DonneesText.months.firstIndex { DonneesText.fold($0) == w } }) {
                return nearest(day: day, month: month + 1, now: now, calendar: calendar, future: future)
            }
            if index > 0, words[index - 1] == "le" || DonneesText.weekdays.contains(words[index - 1]) {
                return nearest(day: day, month: nil, now: now, calendar: calendar, future: future)
            }
        }
        return nil
    }

    private static func nearest(day: Int, month: Int?, now: Date, calendar: Calendar, future: Bool) -> Date? {
        let today: Date = calendar.startOfDay(for: now)
        for offset in 0...366 {
            guard let d = calendar.date(byAdding: .day, value: future ? offset : -offset, to: today) else { continue }
            let c: DateComponents = calendar.dateComponents([.day, .month], from: d)
            if c.day == day && (month == nil || c.month == month) { return calendar.startOfDay(for: d) }
        }
        return nil
    }

    /// « depuis septembre », « depuis lundi » : jusqu'à maintenant.
    static func since(_ words: [String], now: Date, calendar: Calendar) -> AskPeriod? {
        guard let index = words.firstIndex(of: "depuis"), index + 1 < words.count else { return nil }
        let rest: [String] = Array(words[(index + 1)...])
        guard let start = AskRules.period(rest, now: now, calendar: calendar), start.interval.start < now else { return nil }
        return AskPeriod(interval: DateInterval(start: start.interval.start, end: now),
                         label: "depuis le \(DonneesText.day(start.interval.start, calendar: calendar))")
    }

    /// « et la semaine dernière ? », « total de l'année » : une période et rien d'autre.
    var onlyNamesAPeriod: Bool {
        guard AskRules.period(words, now: now, calendar: calendar) != nil else { return false }
        let fillers: Set<String> = ["et", "la", "le", "les", "l", "de", "d", "en", "du", "ce", "cette", "ci", "total", "mois", "semaine", "annee", "an", "hier", "avant",
                                    "aujourd", "hui", "dernier", "derniere", "passe", "passee", "prochain", "prochaine", "week", "end", "weekend", "pour", "depuis"]
        return words.allSatisfy { (w: String) -> Bool in
            fillers.contains(w) || Int(w) != nil || DonneesText.weekdays.contains(w) || DonneesText.months.contains { DonneesText.fold($0) == w }
        }
    }

    // MARK: Réponses

    func special() -> AskAnswer? {
        if words.contains("reste") && !words.contains("ans") || folded.contains("encore a faire") || folded.contains("avant que je fini") || folded.contains("avant la fin") || folded.contains("d ici la fin") { return left() }
        if folded.contains("quel jour") || folded.contains("jour le plus charge") || folded.contains("journee la plus chargee"), folded.contains("plus") { return busiest() }
        if words.contains("avant"), words.contains("heures"), let day = nextNamedDay { return before(day) }
        if DonneesText.hasStem(words, ["moyenne"]) { return average() }
        if words.contains("sup") || DonneesText.hasStem(words, ["supplementaire", "complementaire"]) || ["heures en plus", "heures en trop"].contains(where: { folded.contains($0) }) && words.contains("ai") || folded.contains("fait en trop") { return overtime() }
        if folded.contains("derniere fois") { return last() }
        // « Quel jour je peux voir mes potes ? »
        let meets: Bool = words.contains("voir") && DonneesText.hasStem(words, ["pote", "ami", "copain", "copine", "famille", "parents"])
        if meets, folded.contains("quel jour") || words.contains("peux") && !words.contains("quand") { return free() }
        if words.contains("libre") || words.contains("libres") || words.contains("repos") || words.contains("off") || words.contains("tranquille") { return free() }
        if words.contains("combien"), words.contains("jours") || words.contains("sessions") || words.contains("fois"), !folded.contains("combien d heures"), !folded.contains("derniers jours") || folded.contains("combien de jours") { return count() }
        if words.contains("combien"), words.contains("creneaux") || words.contains("shifts") || words.contains("services"), let slots = slotCount() { return slots }
        if Self.namesPlanning(words) { return AskRules.planning(words + (words.contains("planning") ? [] : ["planning"]), facts: facts, now: now, calendar: calendar) }
        return nil
    }

    func rate(money: (Double) -> String) -> AskAnswer {
        guard let c = facts.contract(on: now, calendar: calendar), let rate = facts.hourlyGross(on: now, contract: c) else {
            return AskAnswer(text: "Je connais pas ton taux horaire. Ajoute-le dans ton contrat et je te réponds.", basis: nil, understood: true)
        }
        return AskAnswer(text: "\(money(rate)) brut de l'heure.", basis: "D'après ton contrat dans l'app.", understood: true)
    }

    func contractHours() -> AskAnswer {
        guard let c = facts.contract(on: now, calendar: calendar), c.weeklyHours > 0 else {
            return AskAnswer(text: "Je connais pas les heures de ton contrat.", basis: nil, understood: true)
        }
        return AskAnswer(text: "\(hoursText(c)) par semaine dans ton contrat.", basis: nil, understood: true)
    }

    /// « Il me reste combien d'heures dans mon contrat ? » : la semaine en cours, faite et prévue.
    func contractLeft() -> AskAnswer {
        guard (facts.contract(on: now, calendar: calendar)?.weeklyHours ?? 0) > 0 else { return contractHours() }
        let week: DateInterval = FactPeriods.week(now, calendar: calendar)
        let done: Int = facts.minutes(in: week, activity: .work, now: now, calendar: calendar)
        let ahead: Int = facts.shifts.filter {
            $0.activity == .work && $0.end > now && $0.start < week.end && !PlanningWeekRules.isOnLeave($0, leaves: facts.leaves, calendar: calendar)
        }.reduce(0) { $0 + $1.minutesLeft(now) }
        let basis: String = DonneesText.doneAndAhead(done, ahead) + "."
        guard let target = ContractHoursInputs.target(facts: whole ?? facts, week: week, now: now, calendar: calendar) else {
            return AskAnswer(text: "Rien à rattraper, t'es en congé cette semaine.", basis: basis, understood: true)
        }
        let hours: String = Formatting.duration(minutes: target.minutes)
        let left: Int = target.minutes - done
        let text: String
        if left <= 0 {
            text = "Tes \(hours) sont faites cette semaine."
        } else if target.isLackExcused {
            text = "\(done > 0 ? "\(Formatting.duration(minutes: done)) faites" : "Rien de fait") sur \(hours) cette semaine, mais elle est incomplète."
        } else {
            text = "Encore \(Formatting.duration(minutes: left)) sur \(hours) cette semaine."
        }
        return AskAnswer(text: text, basis: basis, understood: true)
    }

    private var nextNamedDay: Date? {
        if words.contains("demain") { return Self.nextDay(words, now: now, calendar: calendar) }
        return Self.namedDay(words, now: now, calendar: calendar, future: true) ?? DonneesText.weekdayDate(words, now: now, calendar: calendar, future: true)
    }

    /// « Combien d'heures avant vendredi ? » : ce qui est prévu d'ici là.
    private func before(_ day: Date) -> AskAnswer {
        let kind: ActivityType = AskRules.activity(words)
        let list: [ShiftFact] = facts.shifts.filter { $0.activity == kind && $0.start >= now && $0.start < day }
        let name: String = DonneesText.day(day, calendar: calendar)
        if list.isEmpty { return AskAnswer(text: "Rien de prévu avant \(name).", basis: "D'après ton planning dans l'app.", understood: true) }
        return AskAnswer(text: "\(Formatting.duration(minutes: list.reduce(0) { $0 + $1.minutes })) prévues avant \(name).",
                         basis: "\(DonneesText.plural(list.count, "créneau", "créneaux")) de ton planning.", understood: true)
    }

    /// « Quel jour j'ai le plus bossé ? »
    private func busiest() -> AskAnswer {
        let kind: ActivityType = AskRules.activity(words)
        let p: AskPeriod = AskRules.period(words, now: now, calendar: calendar)
            ?? AskPeriod(interval: FactPeriods.month(now, calendar: calendar), label: "ce mois-ci")
        let days: Set<Date> = Set(facts.sessions.filter { $0.activity == kind && $0.start >= p.interval.start && $0.start < p.interval.end }
            .map { calendar.startOfDay(for: $0.start) })
        let totals: [(day: Date, minutes: Int)] = days.sorted().map { (day: Date) -> (day: Date, minutes: Int) in
            return (day, facts.minutes(in: FactPeriods.day(day, calendar: calendar), activity: kind, now: now, calendar: calendar))
        }
        guard let best = totals.max(by: { $0.minutes < $1.minutes }), best.minutes > 0 else {
            return AskAnswer(text: "J'ai aucune heure notée \(p.label).", basis: nil, understood: true)
        }
        return AskAnswer(text: "\(DonneesText.capitalized(DonneesText.day(best.day, calendar: calendar))), \(Formatting.duration(minutes: best.minutes)).",
                         basis: "Sur \(DonneesText.plural(totals.count, "jour travaillé", "jours travaillés")) \(p.label).", understood: true)
    }

    func nextHoliday() -> AskAnswer {
        let year: Int = calendar.component(.year, from: now)
        let all: [PublicHoliday] = [year, year + 1].flatMap { SchoolCalendarRules.publicHolidays(year: $0, calendar: calendar) }
        guard let next = all.filter({ $0.day > today }).min(by: { $0.day < $1.day }) else { return AskRules.unknown }
        if let now = all.first(where: { $0.day == today }) {
            return AskAnswer(text: "\(now.name), aujourd'hui. Puis \(next.name), \(DonneesText.day(next.day, calendar: calendar)).", basis: nil, understood: true)
        }
        return AskAnswer(text: "\(next.name), \(DonneesText.day(next.day, calendar: calendar)).", basis: nil, understood: true)
    }

    func payday(_ date: Date?) -> AskAnswer {
        guard let date = date else {
            return AskAnswer(text: "Je connais pas ton jour de paie. Note-le dans l'outil Date de paie.", basis: nil, understood: true, moduleID: "pay_date")
        }
        let days: Int = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day ?? 0
        let left: String = days <= 0 ? "c'est aujourd'hui" : "dans \(DonneesText.plural(days, "jour", "jours"))"
        return AskAnswer(text: "Ta paie : \(DonneesText.day(date, calendar: calendar)), \(left).", basis: "D'après l'outil Date de paie.", understood: true, moduleID: "pay_date")
    }

    private func hoursText(_ c: ContractFact) -> String { return Formatting.duration(minutes: Int((c.weeklyHours * 60).rounded())) }

    private func left() -> AskAnswer {
        let kind: ActivityType = AskRules.activity(words)
        // En plein créneau, « il me reste combien de temps » parle de celui-là.
        let isNow: Bool = words.contains("temps") && AskRules.period(words, now: now, calendar: calendar) == nil && facts.shifts.contains { $0.activity == kind && $0.start <= now && $0.end > now }
        if isNow || folded.contains("avant que je fini") || folded.contains("avant la fin") {
            guard let current = ShiftChain.merged(facts.shifts).first(where: { $0.activity == kind && $0.start <= now && $0.end > now }) else {
                return AskRules.planning(["fini"] + (kind == .education ? ["cours"] : []), facts: facts, now: now, calendar: calendar)
            }
            let minutes: Int = Int(current.end.timeIntervalSince(now)) / 60
            return AskAnswer(text: "Encore \(Formatting.duration(minutes: minutes)), tu finis à \(Formatting.clock(current.end, calendar: calendar)).",
                             basis: "D'après ton planning dans l'app.", understood: true)
        }
        let p: AskPeriod = AskRules.period(words.filter { $0 != "reste" }, now: now, calendar: calendar)
            ?? AskPeriod(interval: FactPeriods.week(now, calendar: calendar), label: "cette semaine")
        let coming: [ShiftFact] = facts.shifts.filter { $0.activity == kind && $0.end > now && $0.start >= p.interval.start && $0.start < p.interval.end }
        let ahead: Int = coming.reduce(0) { $0 + $1.minutesLeft(now) }
        let done: Int = facts.minutes(in: p.interval, activity: kind, now: now, calendar: calendar)
        let basis: String = "\(done > 0 ? "\(Formatting.duration(minutes: done)) faites" : "Rien de fait") \(p.label)."
        if ahead == 0 { return AskAnswer(text: "Plus rien de prévu \(p.label).", basis: basis, understood: true) }
        // « Combien de jours de taf il me reste ce mois » : des jours, pas seulement des heures.
        if folded.contains("combien de jours") {
            let days: Int = Set(coming.map { calendar.startOfDay(for: $0.start) }).count
            return AskAnswer(text: "Encore \(DonneesText.plural(days, "jour", "jours")) de \(kind == .work ? "taf" : "cours") \(p.label), \(Formatting.duration(minutes: ahead)).", basis: basis, understood: true)
        }
        return AskAnswer(text: "Encore \(Formatting.duration(minutes: ahead)) prévues \(p.label).", basis: basis, understood: true)
    }

    /// Les huit dernières semaines finies où quelque chose est noté. Une semaine vide n'est pas une semaine à 0 h, comme dans Mon contrat.
    private func average() -> AskAnswer {
        let kind: ActivityType = AskRules.activity(words)
        let weeks: [Int] = (1...8).map { FactPeriods.week(now, calendar: calendar, offset: -$0) }
            .filter { (week: DateInterval) -> Bool in
                kind != .work || !facts.leaves.contains { calendar.startOfDay(for: $0.startDay) < week.end && calendar.startOfDay(for: $0.endDay) >= week.start }
            }
            .map { facts.minutes(in: $0, activity: kind, now: now, calendar: calendar) }.filter { $0 > 0 }
        if weeks.isEmpty { return AskAnswer(text: "Il me faut au moins une semaine complète.", basis: nil, understood: true) }
        return AskAnswer(text: "\(Formatting.duration(minutes: weeks.reduce(0, +) / weeks.count)) par semaine en moyenne.",
                         basis: weeks.count > 1 ? "Sur \(weeks.count) semaines notées, deux mois au plus." : "Sur une seule semaine notée.", understood: true,
                         bars: AskBars.weeks(kind: kind, facts: facts, now: now, calendar: calendar))
    }

    /// Au-dessus du contrat, semaine par semaine.
    private func overtime() -> AskAnswer {
        guard let c = facts.contract(on: now, calendar: calendar), c.weeklyHours > 0 else {
            return AskAnswer(text: "Je connais pas les heures de ton contrat.", basis: nil, understood: true)
        }
        let p: AskPeriod = AskRules.period(words, now: now, calendar: calendar)
            ?? AskPeriod(interval: FactPeriods.month(now, calendar: calendar), label: "ce mois-ci")
        var total: Int = 0
        var week: DateInterval = FactPeriods.week(p.interval.start, calendar: calendar)
        while week.start < min(p.interval.end, now) {
            // Une semaine compte dans la période où elle commence.
            if week.start >= p.interval.start || p.interval.duration < 7 * 86_400 {
                // Avant un avenant, la semaine se compte sur les heures d'alors.
                let then: Double = facts.contract(on: week.start, calendar: calendar).map { $0.weeklyHours > 0 ? $0.weeklyHours : c.weeklyHours } ?? c.weeklyHours
                total += max(0, facts.minutes(in: week, activity: .work, now: now, calendar: calendar) - Int((then * 60).rounded()))
            }
            let next: DateInterval = FactPeriods.week(week.start, calendar: calendar, offset: 1)
            if next.start <= week.start { break }
            week = next
        }
        return AskAnswer(text: total == 0 ? "Aucune heure au-dessus de ton contrat \(p.label)." : "\(Formatting.duration(minutes: total)) au-dessus de ton contrat \(p.label).",
                         basis: "Compté semaine par semaine, contrat de \(hoursText(c)).", understood: true)
    }

    private func last() -> AskAnswer {
        let kind: ActivityType = AskRules.activity(words)
        guard let s = facts.sessions.filter({ $0.activity == kind && $0.end != nil }).max(by: { $0.start < $1.start }), let end = s.end else {
            return AskAnswer(text: "J'ai aucune session notée.", basis: nil, understood: true)
        }
        return AskAnswer(text: "\(DonneesText.capitalized(DonneesText.day(s.start, calendar: calendar))), de \(Formatting.clock(s.start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar)).",
                         basis: s.placeName, understood: true)
    }

    /// Le jour à venir que la question nomme : « après-demain », « demain soir », « samedi », « le 16 ». « Ce soir » tout seul : aujourd'hui.
    static func nextDay(_ words: [String], now: Date, calendar: Calendar) -> Date? {
        let today: Date = calendar.startOfDay(for: now)
        if let index = words.firstIndex(of: "demain") {
            return calendar.date(byAdding: .day, value: index > 0 && words[index - 1] == "apres" ? 2 : 1, to: today)
        }
        if words.contains("aujourd") { return today }
        if let named = namedDay(words, now: now, calendar: calendar, future: true) ?? DonneesText.weekdayDate(words, now: now, calendar: calendar, future: true) { return named }
        return ["soir", "aprem", "tantot"].contains(where: { words.contains($0) }) ? today : nil
    }

    /// « taf », « cours », « avec Léa », « conduite ».
    static func name(_ shift: ShiftFact) -> String {
        if shift.activity == .work { return "taf" }
        if shift.activity == .education { return "cours" }
        return shift.note.isEmpty ? "perso" : shift.note.prefix(1).lowercased() + shift.note.dropFirst()
    }

    /// « à 14h », « le matin », « samedi aprem », « ce soir ». Une heure seule compte pour une heure.
    private var partOfDay: (from: Int, to: Int, label: String, isWide: Bool)? {
        for (index, word) in words.enumerated() {
            let parts: [String] = word.components(separatedBy: "h")
            let isAlone: Bool = index + 1 < words.count && words[index + 1] == "h"
            guard parts.count == 2 || isAlone, let hour = Int(parts[0]), hour < 24 else { continue }
            let from: Int = hour * 60 + (parts.count == 2 ? Int(parts[1]) ?? 0 : 0)
            return (from, from + 60, "à \(Formatting.clock(today.addingTimeInterval(Double(from) * 60), calendar: calendar))", false)
        }
        if words.contains("matin") { return (6 * 60, 12 * 60, "le matin", true) }
        if words.contains("aprem") || folded.contains("apres midi") { return (12 * 60, 18 * 60, "l'après-midi", true) }
        if words.contains("midi") { return (12 * 60, 14 * 60, "à midi", true) }
        if words.contains("soir") || words.contains("soiree") { return (18 * 60, 24 * 60, "le soir", true) }
        return nil
    }

    /// « Ce week-end », « le week-end prochain ». Nil : la question n'en parle pas.
    var weekend: AskPeriod? {
        return folded.contains("week end") || folded.contains("weekend") ? AskRules.period(words, now: now, calendar: calendar) : nil
    }

    func free() -> AskAnswer {
        let basis: String = "D'après ton planning dans l'app."
        if let period = weekend {
            let days: [Date] = [period.interval.start, calendar.date(byAdding: .day, value: 1, to: period.interval.start) ?? period.interval.start].filter { $0 >= today }
            let lines: [String] = days.map { (day: Date) -> String in
                let interval: DateInterval = FactPeriods.day(day, calendar: calendar)
                let list: [String] = facts.shifts.filter { $0.start < interval.end && $0.end > interval.start }.map { "\(Self.name($0)) \(AskRules.span($0, calendar: calendar))" }
                return "\(DonneesText.capitalized(DonneesText.weekdays[calendar.component(.weekday, from: day) - 1])) : \(list.isEmpty ? "libre" : list.joined(separator: ", "))"
            }
            return AskAnswer(text: lines.joined(separator: "\n"), basis: basis, understood: true)
        }
        if let day = Self.nextDay(words, now: now, calendar: calendar) {
            let interval: DateInterval = FactPeriods.day(day, calendar: calendar)
            let list: [ShiftFact] = facts.shifts.filter { $0.start < interval.end && $0.end > interval.start }
            let name: String = DonneesText.day(day, calendar: calendar)
            if list.isEmpty { return AskAnswer(text: "Oui, rien de prévu \(name).", basis: basis, understood: true) }
            if let part = partOfDay, let from = calendar.date(byAdding: .minute, value: part.from, to: interval.start), let to = calendar.date(byAdding: .minute, value: part.to, to: interval.start) {
                let taken: [ShiftFact] = list.filter { $0.start < to && $0.end > from }
                let all: String = DonneesText.capitalized(name) + " : " + list.map { "\(Self.name($0)) \(AskRules.span($0, calendar: calendar))" }.joined(separator: ", ") + "."
                if taken.isEmpty { return AskAnswer(text: "Oui, t'es libre \(name) \(part.label).", basis: all, understood: true) }
                let what: String = taken.map { "\(Self.name($0)) \(AskRules.span($0, calendar: calendar))" }.joined(separator: ", ")
                // Un seul bloc qui laisse du temps avant ou après : l'heure où t'es libre, d'abord.
                let start: Date = taken.map { $0.start }.min() ?? from
                let end: Date = taken.map { $0.end }.max() ?? to
                let answer: String
                if !part.isWide || (start <= from && end >= to) {
                    answer = "Non"
                } else if start <= from, end <= to.addingTimeInterval(-1800) {
                    answer = "À partir de \(Formatting.clock(end, calendar: calendar))"
                } else if end >= to, start >= from.addingTimeInterval(1800) {
                    answer = "Jusqu'à \(Formatting.clock(start, calendar: calendar))"
                } else {
                    answer = "Pas tout du long"
                }
                return AskAnswer(text: "\(answer) : \(what).", basis: "\(DonneesText.capitalized(name)). \(basis)", understood: true)
            }
            let spans: String = list.map { "\(Self.name($0)) \(AskRules.span($0, calendar: calendar))" }.joined(separator: ", ")
            return AskAnswer(text: "Pas toute la journée : \(spans).", basis: "\(DonneesText.capitalized(name)). \(basis)", understood: true)
        }
        guard let ahead = LivedShifts.ahead(facts, now: now, calendar: calendar) else {
            return AskAnswer(text: "Ajoute ton planning et je te réponds.", basis: nil, understood: true)
        }
        // Après le dernier créneau connu, un jour vide peut juste être un planning pas encore arrivé.
        let days: [Date] = (0..<14).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }.filter { (d: Date) -> Bool in
            let interval: DateInterval = FactPeriods.day(d, calendar: calendar)
            return d < ahead.last && !ahead.facts.shifts.contains { $0.activity != .personal && $0.start < interval.end && $0.end > interval.start }
        }
        let known: String = ahead.isUsual ? "D'après ton planning et tes jours d'habitude." : basis
        guard let first = days.first else { return AskAnswer(text: "Aucun jour libre jusqu'au \(DonneesText.day(ahead.last, calendar: calendar)).", basis: known, understood: true) }
        let names: String = days.prefix(3).map { DonneesText.day($0, calendar: calendar) }.joined(separator: ", ")
        return AskAnswer(text: days.count == 1 ? "\(DonneesText.capitalized(DonneesText.day(first, calendar: calendar)))." : "\(DonneesText.capitalized(names)).",
                         basis: known, understood: true)
    }

    /// « Combien de créneaux ce mois-ci ? » : les faits et ceux qui restent.
    private func slotCount() -> AskAnswer? {
        let p: AskPeriod = AskRules.period(words, now: now, calendar: calendar) ?? AskPeriod(interval: FactPeriods.month(now, calendar: calendar), label: "ce mois-ci")
        let done: Int = facts.sessions.filter { $0.activity == .work && $0.start >= p.interval.start && $0.start < min(p.interval.end, now) }.count
        let ahead: Int = facts.shifts.filter { $0.activity == .work && $0.start >= max(p.interval.start, now) && $0.start < p.interval.end }.count
        let all: String = DonneesText.plural(done + ahead, "créneau", "créneaux")
        if done + ahead == 0 { return AskAnswer(text: "Aucun créneau de taf \(p.label).", basis: nil, understood: true) }
        return AskAnswer(text: "\(all) de taf \(p.label)" + (done > 0 && ahead > 0 ? ", dont \(ahead) à venir." : "."), basis: nil, understood: true)
    }

    /// « Combien de jours sans bosser ? » : les jours déjà passés sans taf.
    private func idle(_ p: AskPeriod) -> AskAnswer {
        let worked: Set<Date> = Set(facts.sessions.filter { $0.activity == .work }.map { calendar.startOfDay(for: $0.start) })
        let start: Date = calendar.startOfDay(for: p.interval.start)
        let end: Date = min(p.interval.end, calendar.startOfDay(for: now))
        let days: [Date] = (0..<400).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.filter { $0 < end }
        // Avant tes premières heures notées, l'app ne sait pas.
        guard let first = worked.min(), let last = days.last, last >= first else {
            return AskAnswer(text: "Aucune heure de taf notée \(p.label), je peux pas compter.", basis: nil, understood: true)
        }
        let known: [Date] = days.filter { $0 >= first }
        return AskAnswer(text: "\(DonneesText.plural(known.filter { !worked.contains($0) }.count, "jour", "jours")) sans taf \(p.label).", basis: "Jusqu'à hier, d'après tes heures notées.", understood: true, moduleID: "rest_alert")
    }

    private func count() -> AskAnswer {
        let kind: ActivityType = AskRules.activity(words)
        let p: AskPeriod = AskRules.period(words, now: now, calendar: calendar)
            ?? AskPeriod(interval: FactPeriods.month(now, calendar: calendar), label: "ce mois-ci")
        if words.contains("sans"), words.contains("jours"), DonneesText.hasStem(words, ["boss", "travail", "taf"]) { return idle(p) }
        let list: [SessionFact] = facts.sessions.filter { $0.activity == kind && $0.start >= p.interval.start && $0.start < p.interval.end }
        if words.contains("sessions") { return AskAnswer(text: "\(DonneesText.plural(list.count, "session", "sessions")) \(p.label).", basis: nil, understood: true) }
        var dates: Set<Date> = Set(list.map { calendar.startOfDay(for: $0.start) })
        // « Je bosse combien de jours cette semaine ? » : les jours faits et ceux qui restent.
        let isPast: Bool = words.contains("ai") || words.contains("fait")
        if !isPast, p.interval.end > now {
            let ahead: [ShiftFact] = facts.shifts.filter { $0.activity == kind && $0.start >= now && $0.start >= p.interval.start && $0.start < p.interval.end }
            dates.formUnion(ahead.map { calendar.startOfDay(for: $0.start) })
        }
        let days: Int = dates.count
        return AskAnswer(text: "\(DonneesText.plural(days, "jour", "jours")) de \(kind == .work ? "taf" : "cours") \(p.label).", basis: nil, understood: true)
    }
}
