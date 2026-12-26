import Foundation

/// Petits textes et statistiques partagés par les modules du quotidien.
enum QuoText {
    /// Majuscule sur la première lettre seulement.
    static func sentenceCase(_ text: String) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased() + String(text.dropFirst())
    }

    static func median(_ values: [Int]) -> Int? {
        if values.isEmpty { return nil }
        let sorted: [Int] = values.sorted()
        let mid: Int = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[mid] }
        return (sorted[mid - 1] + sorted[mid]) / 2
    }

    static func minutesOfDay(_ date: Date, calendar: Calendar) -> Int {
        let c: DateComponents = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// Heure du jour donnée, à l'horloge (juste même un jour de changement d'heure).
    static func date(on day: Date, minutes: Int, calendar: Calendar) -> Date? {
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: calendar.startOfDay(for: day))
    }

    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c: DateComponents = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
}

// MARK: Brief du matin (section 87)

struct QuoBriefSettings: Codable, Equatable {
    /// Vrai : un peu avant le premier créneau. Faux : heure fixe.
    var isAutomatic: Bool = true
    var fixedMinutes: Int = 7 * 60
    var leadMinutes: Int = 60
    /// Jamais avant cette heure en mode automatique.
    var earliestMinutes: Int = 6 * 60
    var showsPending: Bool = true
    var showsWeekTotal: Bool = false
}

enum QuoBriefRules {
    /// Un premier créneau à 18:00 se lit le matin, pas à 17:00.
    static let latestMinutes: Int = 10 * 60

    /// Créneaux de taf et de cours qui commencent ce jour-là, dans l'ordre. Un jour de congé n'en a pas pour le taf.
    static func shifts(on day: Date, facts: AppFacts, calendar: Calendar) -> [ShiftFact] {
        let interval: DateInterval = FactPeriods.day(day, calendar: calendar)
        return facts.shifts.filter { $0.start >= interval.start && $0.start < interval.end && !PlanningWeekRules.isOnLeave($0, leaves: facts.leaves, calendar: calendar) }
            .sorted { $0.start < $1.start }
    }

    /// "Cours 08:00 à 17:00, taf 18:00 à 22:00." nil si rien n'est prévu.
    static func sentence(day: Date, facts: AppFacts, calendar: Calendar) -> String? {
        let list: [ShiftFact] = shifts(on: day, facts: facts, calendar: calendar)
        if list.isEmpty { return nil }
        return QuoText.sentenceCase(DayLine.text(list, facts: facts, calendar: calendar)) + "."
    }

    /// Ce que la journée a de particulier : « Jour J : concert. À rendre : maths, ex 12. »
    static func special(day: Date, homework: [Homework], bigDays: [BigDay], lessons: [DrivingLesson] = [], calendar: Calendar) -> String? {
        let due: [Homework] = homework.filter { $0.doneAt == nil && calendar.isDate($0.due, inSameDayAs: day) }
        let big: [String] = bigDays.filter { calendar.isDate($0.date, inSameDayAs: day) }.map { "Jour J : \($0.name)." }
        let driving: [String] = lessons.filter { calendar.isDate($0.start, inSameDayAs: day) }.map { "Conduite de \(Driving.lessonText($0, calendar: calendar))." }
        let parts: [String] = big + driving + (due.isEmpty ? [] : ["À rendre : \(Homeworks.names(due))."])
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    static func pendingCount(facts: AppFacts) -> Int {
        return facts.sessions.filter { !$0.isConfirmed }.count
    }

    /// Texte complet. `withPending` : seulement pour le prochain brief, le nombre peut changer ensuite.
    /// `departure` : heure de départ d'un créneau, quand le trajet est suivi.
    static func body(day: Date, facts: AppFacts, settings: QuoBriefSettings, withPending: Bool, calendar: Calendar,
                     departure: (ShiftFact) -> Date? = { _ in nil }, extra: (Date) -> String? = { _ in nil }) -> String? {
        guard var text = sentence(day: day, facts: facts, calendar: calendar) else { return nil }
        if let first = shifts(on: day, facts: facts, calendar: calendar).first, let leave = departure(first) {
            text += " Départ à \(Formatting.clock(leave, calendar: calendar))."
        }
        if let more = extra(day) { text += " \(more)" }
        let pending: Int = pendingCount(facts: facts)
        if settings.showsPending && withPending && pending > 0 {
            text += pending == 1 ? " 1 session à confirmer." : " \(pending) sessions à confirmer."
        }
        if settings.showsWeekTotal {
            let week: DateInterval = FactPeriods.week(day, calendar: calendar)
            let minutes: Int = facts.withoutLeaveShifts(calendar: calendar).shifts
                .filter { $0.activity == .work && $0.start >= week.start && $0.start < week.end }
                .reduce(0) { $0 + $1.minutes }
            if minutes > 0 { text += " Taf prévu cette semaine : \(Formatting.duration(minutes: minutes))." }
        }
        return text
    }

    /// Une demi-heure au moins avant de partir.
    static let beforeLeaving: TimeInterval = 30 * 60

    static func fireDate(day: Date, facts: AppFacts, settings: QuoBriefSettings, calendar: Calendar, departure: (ShiftFact) -> Date? = { _ in nil }) -> Date? {
        guard let first = shifts(on: day, facts: facts, calendar: calendar).first else { return nil }
        if !settings.isAutomatic { return QuoText.date(on: day, minutes: settings.fixedMinutes, calendar: calendar) }
        let usual: Date = first.start.addingTimeInterval(-Double(settings.leadMinutes) * 60)
        let lead: Date = departure(first).map { min(usual, $0.addingTimeInterval(-beforeLeaving)) } ?? usual
        let wanted: Date = min(lead, QuoText.date(on: day, minutes: latestMinutes, calendar: calendar) ?? lead)
        guard let earliest = QuoText.date(on: day, minutes: settings.earliestMinutes, calendar: calendar) else { return wanted }
        return max(wanted, earliest)
    }

    /// Après une nuit de taf, on dort : pas avant huit heures de sommeil, mais toujours avant l'heure de se préparer.
    static let sleepAfterNight: TimeInterval = 8 * 3600
    static let eveHour: Int = 20

    /// L'heure voulue si elle ne tombe pas dans les heures calmes ni pendant le sommeil d'après une nuit. Sinon la fin du silence,
    /// ou la veille au soir quand il faudra déjà être en route.
    static func sendDate(_ wanted: Date, day: Date, leave: Date, facts: AppFacts, isQuiet: (Date) -> Bool, calendar: Calendar) -> (date: Date, isEve: Bool)? {
        var date: Date = wanted
        let night: ShiftFact? = facts.withoutLeaveShifts(calendar: calendar).shifts.last { (one: ShiftFact) -> Bool in
            one.activity == .work && one.end <= wanted && !calendar.isDate(one.start, inSameDayAs: day) && calendar.isDate(one.end, inSameDayAs: day)
        }
        if let night { date = max(date, min(night.end.addingTimeInterval(sleepAfterNight), leave.addingTimeInterval(-2 * 3600))) }
        let limit: Date = leave.addingTimeInterval(-600)
        while isQuiet(date), date <= limit { date = date.addingTimeInterval(300) }
        if date <= limit { return (date, false) }
        guard let eve = calendar.date(byAdding: .day, value: -1, to: day) else { return nil }
        for hour in stride(from: eveHour, through: 17, by: -1) {
            if let evening = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: eve), !isQuiet(evening) { return (evening, true) }
        }
        return nil
    }

    /// Briefs des 7 prochains jours où quelque chose est prévu. Rien après le début du premier créneau : ce serait trop tard.
    static func reminders(facts: AppFacts, settings: QuoBriefSettings, title: String = "Ta journée", now: Date, calendar: Calendar,
                          isQuiet: (Date) -> Bool = { _ in false },
                          departure: (ShiftFact) -> Date? = { _ in nil }, extra: (Date) -> String? = { _ in nil }) -> [ModuleReminder] {
        var result: [ModuleReminder] = []
        let today: Date = calendar.startOfDay(for: now)
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let wanted = fireDate(day: day, facts: facts, settings: settings, calendar: calendar, departure: departure),
                  let first = shifts(on: day, facts: facts, calendar: calendar).first, wanted <= first.start,
                  let (date, isEve) = sendDate(wanted, day: day, leave: departure(first) ?? first.start, facts: facts, isQuiet: isQuiet, calendar: calendar), date > now,
                  let text = body(day: day, facts: facts, settings: settings, withPending: result.isEmpty, calendar: calendar,
                                  departure: departure, extra: extra)
            else { continue }
            result.append(ModuleReminder(key: QuoText.dayKey(day, calendar: calendar), date: date, title: isEve ? "Demain" : title, body: text))
        }
        return Array(result.prefix(5))
    }
}

// MARK: Assistant de journée (section 153)

struct QuoDayFact: Identifiable, Equatable {
    let id: String
    let sessionID: UUID?
    let title: String
    /// Raison chiffrée, toujours donnée.
    let reason: String
    /// Le créneau resté sans rien, à noter sur place.
    var missed: QuoMissedShift? = nil
}

struct QuoMissedShift: Equatable {
    let shiftID: UUID
    let hours: DateInterval
}

/// Une ligne de la journée : ce qui était prévu et ce qui s'est passé, ensemble.
struct QuoDayRow: Equatable, Identifiable {
    let id: UUID
    let start: Date
    let activity: ActivityType
    let place: String?
    /// « 09:03 à 17:00 », ou « 09:03 » tant que ça tourne.
    let hours: String
    /// « En cours », « Prévu 09:00 à 17:00 », « À venir », « Pas noté ». nil : comme prévu.
    let status: String?
    let sessionID: UUID?
}

enum QuoDayStory {
    /// La journée dans l'ordre. `facts` contient déjà les cours du jour.
    static func agenda(day: Date, facts: AppFacts, now: Date, calendar: Calendar) -> [QuoDayRow] {
        let done: [SessionFact] = sessions(on: day, facts: facts, calendar: calendar)
        let planned: [ShiftFact] = ShiftChain.merged(QuoBriefRules.shifts(on: day, facts: facts, calendar: calendar))
        func span(_ start: Date, _ end: Date) -> String {
            return "\(Formatting.clock(start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar))"
        }
        var rows: [QuoDayRow] = done.map { (s: SessionFact) -> QuoDayRow in
            let plan: ShiftFact? = ShiftChain.slot(for: s, in: planned, now: now)
            var status: String? = nil
            if s.isRunning {
                status = plan.map { "En cours, fin prévue \(Formatting.clock($0.end, calendar: calendar))" } ?? "En cours"
            } else if let plan = plan, let end = s.end,
                      abs(s.start.timeIntervalSince(plan.start)) >= 300 || abs(end.timeIntervalSince(plan.end)) >= 300 {
                status = "Prévu \(span(plan.start, plan.end))"
            }
            return QuoDayRow(id: s.id, start: s.start, activity: s.activity, place: s.placeName ?? facts.place(s.placeID)?.name,
                             hours: s.end.map { span(s.start, $0) } ?? Formatting.clock(s.start, calendar: calendar), status: status, sessionID: s.id)
        }
        for p in planned where !done.contains(where: { ShiftChain.covers($0, p, now: now) }) {
            rows.append(QuoDayRow(id: p.id, start: p.start, activity: p.activity, place: facts.place(p.placeID)?.name, hours: span(p.start, p.end),
                                  status: p.start > now ? "À venir" : p.end > now ? "En cours, pas noté" : "Pas noté", sessionID: nil))
        }
        return rows.sorted { $0.start < $1.start }
    }

    /// Sessions comparables nécessaires avant de parler d'habitude (spec 153 : 8).
    static let minimumSample: Int = 8

    static func sessions(on day: Date, facts: AppFacts, calendar: Calendar) -> [SessionFact] {
        let interval: DateInterval = FactPeriods.day(day, calendar: calendar)
        return facts.sessions.filter { $0.start >= interval.start && $0.start < interval.end }
    }

    /// "Cours de 08:05 à 12:02, taf de 17:56 à 21:00."
    static func story(day: Date, facts: AppFacts, calendar: Calendar) -> String? {
        let list: [SessionFact] = sessions(on: day, facts: facts, calendar: calendar)
        if list.isEmpty { return nil }
        let parts: [String] = list.map { (s: SessionFact) -> String in
            let name: String = s.activity.title.lowercased()
            let start: String = Formatting.clock(s.start, calendar: calendar)
            guard let end = s.end else { return "\(name) depuis \(start)" }
            return "\(name) de \(start) à \(Formatting.clock(end, calendar: calendar))"
        }
        return QuoText.sentenceCase(parts.joined(separator: ", ")) + "."
    }

    /// Ce qui sort de l'ordinaire. Comparé au planning du jour s'il existe, sinon aux sessions du même lieu et de la même activité.
    static func unusual(day: Date, facts: AppFacts, thresholdMinutes: Int, now: Date, calendar: Calendar) -> [QuoDayFact] {
        let list: [SessionFact] = sessions(on: day, facts: facts, calendar: calendar)
        let shifts: [ShiftFact] = ShiftChain.merged(QuoBriefRules.shifts(on: day, facts: facts, calendar: calendar))
        let onLeave: Bool = facts.leaves.contains { (l: LeaveFact) -> Bool in
            let d: Date = calendar.startOfDay(for: day)
            return calendar.startOfDay(for: l.startDay) <= d && calendar.startOfDay(for: l.endDay) >= d
        }
        var found: [QuoDayFact] = []
        for s in list {
            if onLeave && s.activity == .work {
                found.append(QuoDayFact(id: "leave-\(s.id.uuidString)", sessionID: s.id, title: "Du taf un jour de congé",
                                        reason: "Un congé est posé ce jour-là, et une session de taf est notée."))
                continue
            }
            guard let end = s.end else { continue }
            let match: ShiftFact? = ShiftChain.slot(for: s, in: shifts, now: now)
            if let shift = match {
                if let fact = againstPlan(s, end: end, shift: shift, threshold: thresholdMinutes, calendar: calendar) { found.append(fact) }
            } else if let fact = againstHabit(s, facts: facts, day: day, threshold: thresholdMinutes, now: now, calendar: calendar) {
                found.append(fact)
            }
        }
        if onLeave { return found }
        for shift in shifts where shift.end.addingTimeInterval(3600) <= now && (shift.activity == .work || shift.activity == .education) {
            let covered: Bool = facts.sessions.contains { ShiftChain.covers($0, shift, now: now) }
            if !covered {
                let start: String = Formatting.clock(shift.start, calendar: calendar)
                let end: String = Formatting.clock(shift.end, calendar: calendar)
                found.append(QuoDayFact(id: "missing-\(shift.id.uuidString)", sessionID: nil,
                                        title: "\(shift.activity.title) prévu, rien de noté",
                                        reason: "\(start) à \(end) au planning, aucune session sur ce créneau.",
                                        missed: QuoMissedShift(shiftID: shift.id, hours: DateInterval(start: shift.start, end: shift.end))))
            }
        }
        return found
    }

    private static func againstPlan(_ s: SessionFact, end: Date, shift: ShiftFact, threshold: Int, calendar: Calendar) -> QuoDayFact? {
        let late: Int = Int((end.timeIntervalSince(shift.end) / 60).rounded())
        let arrival: Int = Int((s.start.timeIntervalSince(shift.start) / 60).rounded())
        if abs(late) >= threshold {
            let word: String = late > 0 ? "après" : "avant"
            return QuoDayFact(id: "end-\(s.id.uuidString)", sessionID: s.id,
                              title: "Départ \(Formatting.duration(minutes: abs(late))) \(word) la fin prévue",
                              reason: "Prévu \(Formatting.clock(shift.end, calendar: calendar)), réel \(Formatting.clock(end, calendar: calendar)).")
        }
        if abs(arrival) >= threshold {
            let word: String = arrival > 0 ? "après" : "avant"
            return QuoDayFact(id: "start-\(s.id.uuidString)", sessionID: s.id,
                              title: "Arrivée \(Formatting.duration(minutes: abs(arrival))) \(word) l'heure prévue",
                              reason: "Prévu \(Formatting.clock(shift.start, calendar: calendar)), réel \(Formatting.clock(s.start, calendar: calendar)).")
        }
        return nil
    }

    /// Médiane et écart absolu médian (MAD) : robustes aux journées bizarres.
    private static func againstHabit(_ s: SessionFact, facts: AppFacts, day: Date, threshold: Int, now: Date, calendar: Calendar) -> QuoDayFact? {
        guard let place = s.placeID else { return nil }
        let dayStart: Date = calendar.startOfDay(for: day)
        let durations: [Int] = facts.sessions
            .filter { $0.placeID == place && $0.activity == s.activity && $0.end != nil && $0.start < dayStart }
            .suffix(40)
            .map { $0.exactMinutes(now: now) }
        guard durations.count >= minimumSample, let usual = QuoText.median(durations),
              let spread = QuoText.median(durations.map { abs($0 - usual) }) else { return nil }
        let real: Int = s.exactMinutes(now: now)
        // 1,4826 x MAD estime l'écart type ; 3 fois cet écart est nettement hors de l'habitude.
        let limit: Double = max(Double(threshold), 3 * 1.4826 * Double(spread))
        if Double(abs(real - usual)) < limit { return nil }
        return QuoDayFact(id: "length-\(s.id.uuidString)", sessionID: s.id,
                          title: "\(s.activity.title) plus \(real > usual ? "long" : "court") que d'habitude",
                          reason: "D'habitude \(Formatting.duration(minutes: usual)) ici, cette fois \(Formatting.duration(minutes: real)) (\(durations.count) sessions comparées).")
    }
}

// MARK: Compte à rebours de fin de journée (section 82)

struct QuoExpectedEnd: Equatable {
    let date: Date
    /// Vrai : planning. Faux : habitude du créneau.
    let isPlanned: Bool
}

enum QuoCountdownRules {
    static let thresholds: [Int] = [60, 30, 15]
    /// Sessions comparables nécessaires pour deviner une fin par habitude (choix de l'app).
    static let habitSample: Int = 4

    static func expectedEnd(for s: SessionFact, facts: AppFacts, calendar: Calendar, now: Date? = nil) -> QuoExpectedEnd? {
        if let end = DaySummary.plannedEnd(sessionStart: s.start, activity: s.activity, shifts: facts.shifts, now: now) {
            return QuoExpectedEnd(date: end, isPlanned: true)
        }
        guard let place = s.placeID else { return nil }
        let weekday: Int = calendar.component(.weekday, from: s.start)
        let minute: Int = QuoText.minutesOfDay(s.start, calendar: calendar)
        let durations: [Int] = facts.sessions
            .filter { (o: SessionFact) -> Bool in
                guard o.end != nil, o.id != s.id, o.placeID == place, o.activity == s.activity, o.start < s.start else { return false }
                return calendar.component(.weekday, from: o.start) == weekday
                    && abs(QuoText.minutesOfDay(o.start, calendar: calendar) - minute) <= 60
            }
            .suffix(8)
            .map { $0.exactMinutes(now: s.start) }
        guard durations.count >= habitSample, let usual = QuoText.median(durations) else { return nil }
        return QuoExpectedEnd(date: s.start.addingTimeInterval(Double(usual) * 60), isPlanned: false)
    }

    /// Fins à toucher quand l'app ne la connaît pas : chaque demi-heure pendant deux heures, puis chaque heure, jusqu'à dix heures de présence.
    static func endChoices(start: Date, now: Date, calendar: Calendar) -> [Date] {
        let day: Date = calendar.startOfDay(for: now)
        let first: Int = QuoText.minutesOfDay(now.addingTimeInterval(600), calendar: calendar) / 30 + 1
        var result: [Date] = []
        for half in first..<(first + 24) {
            guard let date = calendar.date(byAdding: .minute, value: half * 30, to: day) else { continue }
            if date.timeIntervalSince(start) > 10 * 3600 || result.count == 10 { break }
            if result.count < 4 || half % 2 == 0 { result.append(date) }
        }
        return result
    }

    /// Le créneau posé quand on dit à quelle heure on finit : il part du quart d'heure le plus proche de l'arrivée.
    static func shiftStart(arrival: Date, calendar: Calendar) -> Date {
        let day: Date = calendar.startOfDay(for: arrival)
        let quarters: Int = Int((arrival.timeIntervalSince(day) / 900).rounded())
        return calendar.date(byAdding: .minute, value: quarters * 15, to: day) ?? arrival
    }

    static func text(threshold: Int) -> String {
        switch threshold {
        case 60: return "Plus qu'une heure, tu tiens le bon bout."
        case 30: return "Plus que 30 minutes."
        default: return "Plus que \(threshold) minutes, c'est presque fini."
        }
    }

    /// La fin à annoncer : celle de la session en cours, sinon celle du prochain créneau d'ici demain. Si tu ne pointes pas, elle sonne quand même.
    static func nextEnd(facts: AppFacts, now: Date, calendar: Calendar) -> Date? {
        if let running = facts.running { return expectedEnd(for: running, facts: facts, calendar: calendar, now: now)?.date }
        let ahead: [ShiftFact] = facts.withoutLeaveShifts(calendar: calendar).shifts.filter { $0.activity == .work || $0.activity == .education }
        guard let next = ShiftChain.merged(ahead).first(where: { $0.start > now }), next.start.timeIntervalSince(now) < 86_400 else { return nil }
        return next.end
    }

    static func reminders(end: Date, enabled: Set<Int>, now: Date) -> [ModuleReminder] {
        return thresholds
            .filter { enabled.contains($0) }
            .map { ModuleReminder(key: "\($0)", date: end.addingTimeInterval(-Double($0) * 60), title: "Bientôt fini", body: text(threshold: $0)) }
            .filter { $0.date > now }
    }
}
