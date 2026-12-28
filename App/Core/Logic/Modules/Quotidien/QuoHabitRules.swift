import Foundation

// MARK: Check avant de partir (section 76)

struct QuoChecklist: Codable, Equatable {
    var workItems: [String] = []
    var studyItems: [String] = []
    var leadMinutes: Int = 60
    var remindersOn: Bool = true
    /// Ce qui est coché, valable pour `checkedDay` seulement.
    var checked: Set<String> = []
    var checkedDay: String = ""

    func items(for activity: ActivityType) -> [String] {
        switch activity {
        case .work: return workItems
        case .education: return studyItems
        case .shopping, .personal, .travel, .unknown: return []
        }
    }

    mutating func setItems(_ items: [String], for activity: ActivityType) {
        if activity == .education { studyItems = items } else { workItems = items }
    }

    func isChecked(_ item: String, day: String) -> Bool {
        return checkedDay == day && checked.contains(item)
    }

    mutating func toggle(_ item: String, day: String) {
        if checkedDay != day {
            checkedDay = day
            checked = []
        }
        if checked.contains(item) { checked.remove(item) } else { checked.insert(item) }
    }

    mutating func checkAll(_ activity: ActivityType, day: String) {
        if checkedDay != day { checked = [] }
        checkedDay = day
        checked.formUnion(items(for: activity))
    }

    func isComplete(_ activity: ActivityType, day: String) -> Bool {
        return items(for: activity).allSatisfy { isChecked($0, day: day) }
    }
}

enum QuoChecklistRules {
    /// Proposés d'un toucher, selon où tu vas.
    static func examples(for activity: ActivityType) -> [String] {
        return activity == .education ? ["Clés", "Carte", "Ordi", "Cahier", "Trousse", "Calculatrice", "Chargeur", "Gourde"]
                                      : ["Clés", "Badge", "Tenue", "Chaussures", "Carte", "Repas", "Gourde", "Chargeur"]
    }

    private static let symbols: [(stems: [String], symbol: String)] = [
        (["calculatrice"], "plus.forwardslash.minus"), (["chargeur", "batterie", "cable"], "battery.100percent.bolt"), (["cle"], "key.fill"), (["badge"], "person.text.rectangle.fill"),
        (["tenue", "veste", "gilet", "polo", "blouse", "tshirt", "t-shirt"], "tshirt.fill"), (["chaussure", "basket"], "shoe.fill"),
        (["carte", "portefeuille", "navigo", "pass"], "creditcard.fill"), (["repas", "gamelle", "sandwich", "gouter", "manger"], "takeoutbag.and.cup.and.straw.fill"),
        (["gourde", "eau", "bouteille"], "waterbottle.fill"), (["ordi", "pc", "mac"], "laptopcomputer"), (["cahier", "livre", "classeur", "manuel"], "book.closed.fill"),
        (["trousse", "stylo", "crayon"], "pencil"), (["ecouteur", "casque", "airpods"], "headphones"), (["tel", "portable", "iphone"], "iphone"),
        (["parapluie"], "umbrella.fill"), (["lunette"], "eyeglasses"), (["papier", "fiche", "dossier", "contrat"], "doc.fill"), (["medoc", "medicament", "ventoline"], "pills.fill"),
        (["sac"], "bag.fill")
    ]

    static var allSymbols: [String] { return symbols.map { $0.symbol } }

    /// « Clés de la caisse » donne une clé. Nil : la première lettre suffit.
    static func symbol(for item: String) -> String? {
        let words: [String] = item.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .split(whereSeparator: { !$0.isLetter && $0 != "-" }).map { String($0) }
        // Un mot court doit être entier, au pluriel près : « pc » n'est pas « pcr ».
        func fits(_ word: String, _ stem: String) -> Bool {
            return stem.count <= 3 ? word == stem || word == stem + "s" : word.hasPrefix(stem)
        }
        for word in words {
            if let found = symbols.first(where: { $0.stems.contains { fits(word, $0) } }) { return found.symbol }
        }
        return nil
    }

    /// Moins de deux heures entre les deux : tu ne repasses pas chez toi.
    private static let directGap: TimeInterval = 2 * 3600

    /// Quand tu quittes la maison pour ce créneau : avant les cours qui le précèdent.
    private static func leaving(for shift: ShiftFact, in shifts: [ShiftFact]) -> Date {
        var start: Date = shift.start
        for one in shifts.reversed() where one.start < start && one.activity != shift.activity && (one.activity == .work || one.activity == .education) {
            if one.end <= start, start.timeIntervalSince(one.end) < directGap { start = one.start }
        }
        return start
    }

    /// Le sac à faire maintenant : celui du taf aussi, le matin avant les cours.
    static func due(list: QuoChecklist, facts: AppFacts, now: Date, calendar: Calendar) -> ShiftFact? {
        let shifts: [ShiftFact] = ShiftChain.merged(facts.withoutLeaveShifts(calendar: calendar).shifts)
        return shifts.first { (s: ShiftFact) -> Bool in
            if s.start <= now || s.start > now.addingTimeInterval(86_400) || list.items(for: s.activity).isEmpty { return false }
            let left: TimeInterval = leaving(for: s, in: shifts).timeIntervalSince(now)
            return left > 0 && left <= Double(list.leadMinutes) * 60 && !list.isComplete(s.activity, day: QuoText.dayKey(s.start, calendar: calendar))
        }
    }

    /// Un rappel avant chaque prochain créneau dont la liste n'est pas vide, un seul par jour et par activité.
    static func reminders(list: QuoChecklist, facts: AppFacts, now: Date, calendar: Calendar) -> [ModuleReminder] {
        if !list.remindersOn { return [] }
        var seen: Set<String> = []
        var result: [ModuleReminder] = []
        let shifts: [ShiftFact] = ShiftChain.merged(facts.withoutLeaveShifts(calendar: calendar).shifts)
        for s in shifts where s.start > now {
            let items: [String] = list.items(for: s.activity)
            let day: String = QuoText.dayKey(s.start, calendar: calendar)
            let key: String = "\(day)-\(s.activity.rawValue)"
            if items.isEmpty || seen.contains(key) || list.isComplete(s.activity, day: day) { continue }
            seen.insert(key)
            // Le taf juste après les cours : le sac se fait le matin, pas en classe.
            let first: Date = leaving(for: s, in: shifts)
            let date: Date = first.addingTimeInterval(-Double(list.leadMinutes) * 60)
            if date <= now { continue }
            let names: String = items.joined(separator: ", ")
            if let twin = result.firstIndex(where: { $0.date == date }) {
                let old: ModuleReminder = result[twin]
                result[twin] = ModuleReminder(key: old.key, date: old.date, title: old.title, body: old.body + " Pour \(s.activity == .work ? "le taf" : "les cours") : \(names).")
                continue
            }
            let after: String = first == s.start ? "" : "Pour \(s.activity == .work ? "le taf" : "les cours") de \(Formatting.clock(s.start, calendar: calendar)) : "
            result.append(ModuleReminder(key: key, date: date, title: "Check rapide avant de partir ?", body: "\(after)\(names)."))
            if result.count == 5 { break }
        }
        return result
    }
}

// MARK: Rappel de badgeuse (section 75)

struct QuoEmployerHours: Codable, Equatable, Identifiable {
    /// Minuit du jour.
    var day: Date
    var minutes: Int
    var id: Date { return day }
}

struct QuoBadgeData: Codable, Equatable {
    var remindsArrival: Bool = true
    var remindsDeparture: Bool = true
    var delayMinutes: Int = 10
    var entries: [QuoEmployerHours] = []

    mutating func set(day: Date, minutes: Int) {
        entries.removeAll(where: { $0.day == day })
        entries.append(QuoEmployerHours(day: day, minutes: minutes))
        entries.sort { $0.day > $1.day }
    }
}

enum QuoBadgeRules {
    /// Écart à partir duquel un jour compte comme différent, et nombre de jours pour parler d'écart récurrent (choix de l'app).
    static let gapMinutes: Int = 5
    static let recurringDays: Int = 3

    static func appMinutes(day: Date, facts: AppFacts, now: Date, calendar: Calendar) -> Int {
        return facts.sessions(in: FactPeriods.day(day, calendar: calendar), activity: .work, now: now)
            .filter { calendar.isDate($0.start, inSameDayAs: day) }
            .reduce(0) { $0 + $1.exactMinutes(now: now) }
    }

    /// Le jour à pointer : aujourd'hui si tu bosses, sinon le dernier jour de taf de la semaine passée qui n'a pas de pointage.
    static func startDay(facts: AppFacts, entries: [QuoEmployerHours], now: Date, calendar: Calendar) -> Date {
        let today: Date = calendar.startOfDay(for: now)
        for back in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { continue }
            if appMinutes(day: day, facts: facts, now: now, calendar: calendar) > 0 && !entries.contains(where: { $0.day == day }) { return day }
        }
        return today
    }

    /// "Selon l'app 6 h 30, selon ton employeur 6 h 15, écart 15 min."
    static func comparison(app: Int, employer: Int) -> String {
        let gap: Int = abs(app - employer)
        let tail: String = gap == 0 ? "pareil" : "écart \(Formatting.duration(minutes: gap))"
        return "Selon l'app \(Formatting.duration(minutes: app)), selon ton employeur \(Formatting.duration(minutes: employer)), \(tail)."
    }

    /// Écart médian (app moins employeur) s'il est récurrent dans le même sens, sinon nil.
    static func recurringGap(_ gaps: [Int]) -> Int? {
        let above: [Int] = gaps.filter { $0 >= gapMinutes }
        let below: [Int] = gaps.filter { $0 <= -gapMinutes }
        if above.count >= recurringDays && above.count > below.count { return QuoText.median(above) }
        if below.count >= recurringDays && below.count > above.count { return QuoText.median(below) }
        return nil
    }

    /// Jamais avant la 6e minute : la détection attend 5 minutes de présence.
    static func arrivalReminderDate(start: Date, delayMinutes: Int) -> Date {
        return start.addingTimeInterval(Double(max(6, delayMinutes)) * 60)
    }
}

// MARK: Journée difficile (section 83)

struct RoughDay: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var date: Date
    var tags: [String] = []
    var note: String = ""
}

enum RoughDayStore {
    /// Date de la dernière journée marquée : l'Accueil adoucit son message ce jour-là.
    static let lastDayKey: String = "plt.rough_day.last"
    static let tags: [String] = ["Rush", "Clients", "Fatigue", "Stress", "Conflit"]
    static let words: [String] = [
        "Ça arrive. C'est fini pour aujourd'hui, repose-toi.",
        "Noté. Prends soin de toi ce soir.",
        "C'était lourd, et t'es arrivé au bout. Souffle un peu."
    ]

    static func word(for date: Date, calendar: Calendar) -> String {
        let day: Int = calendar.component(.day, from: date)
        return words[day % words.count]
    }

    /// Une note de journée « Dur » compte aussi, et un jour ne compte qu'une fois.
    static func count(_ days: [RoughDay], notes: [DayNote] = [], inMonthOf date: Date, calendar: Calendar) -> Int {
        let month: DateInterval = FactPeriods.month(date, calendar: calendar)
        let all: [Date] = days.map { $0.date } + notes.filter { isHard($0) }.map { $0.day }
        return Set(all.filter { $0 >= month.start && $0 < month.end }.map { calendar.startOfDay(for: $0) }).count
    }

    static func isHard(_ note: DayNote) -> Bool { return note.mood == "Dur" }

    /// Marquée ici, ou notée « Dur » dans les notes de journée.
    static func isRough(_ day: Date, marked: Double, notes: [DayNote], calendar: Calendar) -> Bool {
        return calendar.isDate(Date(timeIntervalSince1970: marked), inSameDayAs: day)
            || notes.contains { isHard($0) && calendar.isDate($0.day, inSameDayAs: day) }
    }
}

// MARK: Vacances (sections 73 et 119)

enum QuoVacationRules {
    /// "jusqu'au lundi 4 janvier" : `end` est le minuit du jour de reprise.
    static func stateText(_ pause: VacationPause?, now: Date, calendar: Calendar) -> String {
        guard let pause = pause, !pause.isOver(now) else { return "Le suivi tourne normalement" }
        if pause.start > now {
            return "Pause programmée à partir du \(Formatting.dayTitle(pause.start, calendar: calendar))"
        }
        guard let end = pause.end else { return "Tout est en pause jusqu'à nouvel ordre" }
        return "Tout est en pause. Reprise le \(Formatting.dayTitle(end, calendar: calendar))"
    }

    /// Dates proposées : le congé en cours ou à venir, sinon les vacances scolaires en cours, sinon une semaine.
    static func suggestion(leaves: [LeaveFact], breaks: [DateInterval], now: Date, calendar: Calendar) -> (first: Date, last: Date) {
        let today: Date = calendar.startOfDay(for: now)
        let horizon: Date = calendar.date(byAdding: .day, value: 30, to: today) ?? today
        let next: LeaveFact? = leaves.filter { $0.isVacation && $0.endDay >= today && $0.startDay <= horizon }.min { $0.startDay < $1.startDay }
        if let leave = next { return (max(calendar.startOfDay(for: leave.startDay), today), calendar.startOfDay(for: leave.endDay)) }
        if let current = breaks.first(where: { $0.start <= today && $0.end >= today }) { return (today, current.end) }
        return (today, calendar.date(byAdding: .day, value: 7, to: today) ?? today)
    }

    /// Vrai si chaque jour de la période est déjà dans un congé noté : rien à poser.
    static func isCovered(first: Date, last: Date, leaves: [LeaveFact], calendar: Calendar) -> Bool {
        let end: Date = calendar.startOfDay(for: last)
        var day: Date = calendar.startOfDay(for: first)
        while day <= end {
            let isOff: Bool = leaves.contains { PlanningRules.leaveCovers(day: day, startDay: $0.startDay, endDay: $0.endDay, calendar: calendar) }
            guard isOff, let next = calendar.date(byAdding: .day, value: 1, to: day) else { return false }
            day = next
        }
        return true
    }

    /// Dernier jour de vacances choisi, inclus : la reprise est le minuit suivant.
    static func pause(firstDay: Date, lastDay: Date?, calendar: Calendar) -> VacationPause {
        let start: Date = calendar.startOfDay(for: firstDay)
        guard let last = lastDay else { return VacationPause(start: start, end: nil) }
        let lastStart: Date = max(calendar.startOfDay(for: last), start)
        return VacationPause(start: start, end: calendar.date(byAdding: .day, value: 1, to: lastStart))
    }
}

struct QuoPrepData: Codable, Equatable {
    var departure: Date? = nil
    var done: Set<String> = []
    /// Départ proposé d'après un congé, puis retiré à la main : ne revient pas.
    var declined: Date? = nil
}

struct QuoPrepStep: Identifiable, Equatable {
    let id: String
    let title: String
    /// Module exigé : l'étape disparaît s'il est coupé. nil : toujours là.
    let moduleID: String?
}

enum QuoPrepRules {
    static let all: [QuoPrepStep] = [
        QuoPrepStep(id: "leave", title: "Poser tes congés", moduleID: "leave"),
        QuoPrepStep(id: "blocked", title: "Bloquer la période", moduleID: "blocked_periods"),
        QuoPrepStep(id: "vacation", title: "Programmer le mode vacances", moduleID: "vacation_mode"),
        QuoPrepStep(id: "employer", title: "Prévenir ton employeur", moduleID: nil),
        QuoPrepStep(id: "planning", title: "Vérifier les semaines autour", moduleID: nil)
    ]

    /// L'autocollant de l'étape sur la valise.
    static func symbol(_ id: String) -> String {
        switch id {
        case "leave": return "beach.umbrella.fill"
        case "blocked": return "calendar.badge.minus"
        case "vacation": return "moon.zzz.fill"
        case "employer": return "envelope.fill"
        default: return "calendar"
        }
    }

    static func steps(active: Set<String>) -> [QuoPrepStep] {
        return all.filter { (s: QuoPrepStep) -> Bool in
            guard let id = s.moduleID else { return true }
            return active.contains(id)
        }
    }

    /// Prochain départ connu : le premier jour du prochain congé noté, dans les trois mois.
    static func nextLeave(_ leaves: [LeaveFact], now: Date, calendar: Calendar) -> LeaveFact? {
        let today: Date = calendar.startOfDay(for: now)
        let horizon: Date = calendar.date(byAdding: .day, value: 90, to: today) ?? today
        return leaves.filter { $0.isVacation && $0.startDay >= today && $0.startDay <= horizon }.min { $0.startDay < $1.startDay }
    }

    /// À l'ouverture : un départ passé depuis une semaine repart de zéro, et le prochain congé noté donne la date.
    static func opened(_ data: QuoPrepData, leave: LeaveFact?, now: Date, calendar: Calendar) -> QuoPrepData {
        var result: QuoPrepData = data
        if let old = data.departure, let limit = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: old)), limit <= now {
            result.departure = nil
            result.done = []
        }
        if result.departure == nil, let leave = leave, result.declined != leave.startDay { result.departure = leave.startDay }
        return result
    }

    /// « Dans 10 jours », « Demain ».
    static func countdown(_ departure: Date, now: Date, calendar: Calendar) -> String? {
        let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: departure)).day ?? -1
        if days < 0 { return nil }
        return days == 0 ? "Départ aujourd'hui" : (days == 1 ? "Départ demain" : "Départ dans \(days) jours")
    }

    /// Étapes déjà faites dans l'app : cochées sans qu'on y touche.
    static func alreadyDone(leave: LeaveFact?, pause: VacationPause?, blockedDays: [DateInterval], now: Date) -> Set<String> {
        var done: Set<String> = []
        if let leave = leave {
            done.insert("leave")
            if blockedDays.contains(where: { $0.start <= leave.endDay && $0.end >= leave.startDay }) { done.insert("blocked") }
        }
        if let pause = pause, !pause.isOver(now) { done.insert("vacation") }
        return done
    }

    static func remaining(_ data: QuoPrepData, active: Set<String>) -> Int {
        return steps(active: active).filter { !data.done.contains($0.id) }.count
    }

    /// « Prévenir ton employeur, vérifier les semaines autour. »
    static func leftText(_ data: QuoPrepData, active: Set<String>) -> String {
        let left: [String] = steps(active: active).filter { !data.done.contains($0.id) }.map { $0.title }
        return left.enumerated().map { $0.offset == 0 ? $0.element : $0.element.prefix(1).lowercased() + $0.element.dropFirst() }.joined(separator: ", ") + "."
    }

    /// Un rappel à 18:00 trois jours avant le départ.
    static func reminder(_ data: QuoPrepData, active: Set<String>, now: Date, calendar: Calendar) -> [ModuleReminder] {
        guard let departure = data.departure, remaining(data, active: active) > 0,
              let day = calendar.date(byAdding: .day, value: -3, to: departure),
              let date = QuoText.date(on: day, minutes: 18 * 60, calendar: calendar), date > now else { return [] }
        return [ModuleReminder(key: "depart", date: date, title: "Tu pars dans 3 jours",
                               body: leftText(data, active: active))]
    }

    static func employerMessage(departure: Date?, calendar: Calendar) -> String {
        guard let d = departure else { return "Bonjour, je serai bientôt en congés. Je vous donne les dates dès que possible." }
        return "Bonjour, je serai en congés à partir du \(Formatting.dayTitle(d, calendar: calendar)). N'hésitez pas à me dire s'il y a quelque chose à régler avant."
    }
}
