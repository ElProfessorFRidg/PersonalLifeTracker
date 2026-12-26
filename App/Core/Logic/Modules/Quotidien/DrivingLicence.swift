import Foundation

/// Une leçon de conduite. Passée, elle compte toute seule.
struct DrivingLesson: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var start: Date
    var minutes: Int = 60

    var end: Date { return start.addingTimeInterval(Double(minutes) * 60) }
}

struct DrivingData: Codable, Equatable {
    var isAutomatic: Bool = false
    /// Heures faites avant d'ouvrir l'écran.
    var earlierMinutes: Int = 0
    /// Heures visées. Nil : le minimum de la loi.
    var goalHours: Int? = nil
    var lessons: [DrivingLesson] = []
    var hourCents: Int? = nil
    /// Jour où le code a été obtenu.
    var codeDay: Date? = nil
    var examDay: Date? = nil
    /// Conduite accompagnée : son premier jour et les kilomètres.
    var accompaniedFrom: Date? = nil
    var kilometres: Int = 0

    private static let file: JSONFileStore<DrivingData> = JSONFileStore<DrivingData>(fileName: "module_driving.json")

    static func load() -> DrivingData { return file.load(defaultValue: DrivingData()) }
    func save() { DrivingData.file.save(self) }
}

/// Le permis B : les heures, ce qu'elles coûtent en taf, et les trous du planning où caser la prochaine. Pur.
enum Driving {
    static let moduleID: String = "driving_licence"
    static let sourceURL: String = "https://www.service-public.gouv.fr/particuliers/vosdroits/F2828"
    static let accompaniedURL: String = "https://www.service-public.gouv.fr/particuliers/vosdroits/F2826"
    static let kilometresNeeded: Int = 3000
    static let codeYears: Int = 5
    static let durations: [Int] = [60, 120]
    /// Le temps d'aller de la leçon au taf ou aux cours.
    static let margin: TimeInterval = 45 * 60

    /// Minimum pour un premier permis B : 20 h, 13 h en boîte automatique.
    static func minimumHours(isAutomatic: Bool) -> Int { return isAutomatic ? 13 : 20 }

    static func goalMinutes(_ data: DrivingData) -> Int {
        return max(minimumHours(isAutomatic: data.isAutomatic), data.goalHours ?? 0) * 60
    }

    static func doneMinutes(_ data: DrivingData, now: Date) -> Int {
        return data.earlierMinutes + data.lessons.filter { $0.end <= now }.reduce(0) { $0 + $1.minutes }
    }

    static func upcoming(_ data: DrivingData, now: Date) -> [DrivingLesson] {
        return data.lessons.filter { $0.end > now }.sorted { $0.start < $1.start }
    }

    static func plannedMinutes(_ data: DrivingData, now: Date) -> Int {
        return upcoming(data, now: now).reduce(0) { $0 + $1.minutes }
    }

    static func leftMinutes(_ data: DrivingData, now: Date) -> Int {
        return max(0, goalMinutes(data) - doneMinutes(data, now: now))
    }

    /// Ce que les heures qui restent coûtent, en centimes.
    static func leftCents(_ data: DrivingData, now: Date) -> Int? {
        guard let price = data.hourCents, price > 0 else { return nil }
        return Int((Double(leftMinutes(data, now: now)) / 60 * Double(price)).rounded())
    }

    /// Le jour où le compte est bon, au rythme des quatre dernières semaines et des leçons déjà prises. Nil sans rythme.
    static func finish(_ data: DrivingData, now: Date, calendar: Calendar) -> Date? {
        let goal: Int = goalMinutes(data)
        var total: Int = doneMinutes(data, now: now)
        if total >= goal { return nil }
        let next: [DrivingLesson] = upcoming(data, now: now)
        for lesson in next {
            total += lesson.minutes
            if total >= goal { return calendar.startOfDay(for: lesson.start) }
        }
        guard let from = calendar.date(byAdding: .day, value: -28, to: now) else { return nil }
        let recent: [DrivingLesson] = data.lessons.filter { $0.start >= from }
        guard recent.count >= 2, let first = recent.map({ $0.start }).min(), let last = recent.map({ $0.start }).max() else { return nil }
        let days: Double = max(7, last.timeIntervalSince(first) / 86_400 + 7)
        let perDay: Double = Double(recent.reduce(0) { $0 + $1.minutes }) / days
        let left: Int = Int((Double(goal - total) / perDay).rounded(.up))
        return left > 730 ? nil : calendar.date(byAdding: .day, value: left, to: calendar.startOfDay(for: max(now, next.last?.start ?? now)))
    }

    /// Ce qui n'a pas encore de leçon avant l'examen, en minutes. 0 : tout est casé.
    static func missingBeforeExam(_ data: DrivingData, now: Date, calendar: Calendar) -> Int {
        guard let exam = data.examDay.map({ calendar.startOfDay(for: $0) }), exam >= calendar.startOfDay(for: now) else { return 0 }
        let booked: Int = upcoming(data, now: now).filter { $0.start < exam }.reduce(0) { $0 + $1.minutes }
        return max(0, leftMinutes(data, now: now) - booked)
    }

    // MARK: Le planning

    /// Le taf ou le cours qui tombe sur la leçon.
    static func clash(_ lesson: DrivingLesson, facts: AppFacts, calendar: Calendar) -> ShiftFact? {
        return busy(facts, calendar: calendar).filter { $0.start < lesson.end && $0.end > lesson.start }.min { $0.start < $1.start }
    }

    private static func busy(_ facts: AppFacts, calendar: Calendar) -> [ShiftFact] {
        return facts.shifts.filter { !PlanningWeekRules.isOnLeave($0, leaves: facts.leaves, calendar: calendar) }
    }

    /// Un moment libre par jour, du lundi au samedi, entre 9 h et 19 h, avec le temps de faire la route. Trois jours au plus.
    static func openings(_ data: DrivingData, minutes: Int, facts: AppFacts, now: Date, calendar: Calendar, limit: Int = 3) -> [Date] {
        let taken: [ShiftFact] = busy(facts, calendar: calendar)
        let lessonDays: Set<Date> = Set(upcoming(data, now: now).map { calendar.startOfDay(for: $0.start) })
        let today: Date = calendar.startOfDay(for: now)
        var found: [Date] = []
        for offset in 1...21 {
            guard found.count < limit, let day = calendar.date(byAdding: .day, value: offset, to: today) else { break }
            if calendar.component(.weekday, from: day) == 1 || lessonDays.contains(day) || SchoolCalendarRules.isPublicHoliday(day, calendar: calendar) { continue }
            let choices: [Date] = stride(from: 9 * 60, through: 19 * 60 - minutes, by: 30).compactMap { (minute: Int) -> Date? in
                calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day)
            }
            let free: [Date] = choices.filter { (start: Date) -> Bool in
                let from: Date = start.addingTimeInterval(-margin)
                let to: Date = start.addingTimeInterval(Double(minutes) * 60 + margin)
                return !taken.contains { $0.start < to && $0.end > from }
            }
            // Le plus près de 14 h : ni au réveil, ni dans la nuit d'hiver.
            guard let noon = calendar.date(bySettingHour: 14, minute: 0, second: 0, of: day),
                  let best = free.min(by: { abs($0.timeIntervalSince(noon)) < abs($1.timeIntervalSince(noon)) }) else { continue }
            found.append(best)
        }
        return found
    }

    /// Les leçons comme des moments pris.
    static func shifts(_ data: DrivingData) -> [ShiftFact] {
        return data.lessons.map { ShiftFact(start: $0.start, end: $0.end, activity: .personal, source: moduleID, note: "Conduite") }
    }

    // MARK: Tapé ou dit

    /// « conduite mardi à 14h », « leçon de conduite 14/01 10h 12h », « 2h de conduite samedi 9h ». Sans fin : une heure.
    static func read(_ query: String, now: Date, calendar: Calendar) -> DrivingLesson? {
        var line: String = ModuleCatalog.normalize(query).replacingOccurrences(of: "\u{2019}", with: "'")
        if let done = justDriven(line, now: now, calendar: calendar) { return done }
        guard !line.contains("?"), line.range(of: "\\bconduite\\b|\\bauto[- ]ecole\\b", options: .regularExpression) != nil,
              line.range(of: "accompagnee|permis", options: .regularExpression) == nil else { return nil }
        var minutes: Int? = nil
        if let said = line.range(of: "\\b\\d{1,2} ?h(?:eures?)?(?: ?\\d{2})? (?:de|d') ?(?:conduite|auto[- ]ecole)", options: .regularExpression) {
            minutes = ArgentParse.minutes(line[said].replacingOccurrences(of: " ?(?:de|d') ?(?:conduite|auto[- ]ecole)$", with: "", options: .regularExpression)
                .replacingOccurrences(of: "heures?", with: "h", options: .regularExpression))
            line.replaceSubrange(said, with: " ")
        }
        line = line.replacingOccurrences(of: "^\\s*(?:rappelle[- ]moi|notes?|noter|ajoutes?|ajouter|j'ai|mets)\\b", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\b(?:une |ma |la |mon |un |l')?(?:(?:lecon|cours|seance|heure)s? (?:de |d'|a l'))?(?:conduite|auto[- ]ecole)\\b", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        guard let slot = slot(line, minutes: minutes ?? 60, now: now, calendar: calendar) else { return nil }
        let length: Int = Int(slot.duration) / 60
        return length >= 30 && length <= 240 ? DrivingLesson(start: slot.start, minutes: length) : nil
    }

    /// « J'ai conduit 2h », « j'ai fait 1h30 de conduite » : la leçon finit maintenant.
    private static func justDriven(_ line: String, now: Date, calendar: Calendar) -> DrivingLesson? {
        let long: String = "(\\d{1,2}) ?h(?:eures?)? ?(\\d{2})?"
        guard let m = DonneesText.matches("^j'ai (?:conduit|roule) (?:pendant )?\(long)$|^j'ai fait \(long) (?:de |d')(?:conduite|auto[- ]ecole)$", in: line.trimmingCharacters(in: CharacterSet(charactersIn: " .!"))).first else { return nil }
        let minutes: Int = (Int(m[1]) ?? Int(m[3]) ?? 0) * 60 + (Int(m[2]) ?? Int(m[4]) ?? 0)
        let end: Date = calendar.dateInterval(of: .minute, for: now)?.start ?? now
        return minutes >= 30 && minutes <= 240 ? DrivingLesson(start: end.addingTimeInterval(-Double(minutes) * 60), minutes: minutes) : nil
    }

    /// Une seule heure écrite : la fin se déduit de la durée.
    private static func slot(_ line: String, minutes: Int, now: Date, calendar: Calendar) -> DateInterval? {
        if let found = QuickWish.hours(line, now: now, calendar: calendar) { return found.count == 1 ? found[0] : nil }
        guard let regex = try? NSRegularExpression(pattern: "\\b(\\d{1,2}) ?(?:h|:)(?:eures?)? ?(\\d{2})?\\b") else { return nil }
        let hits: [NSTextCheckingResult] = regex.matches(in: line, range: NSRange(line.startIndex..., in: line))
        guard hits.count == 1, let hourRange = Range(hits[0].range(at: 1), in: line), let hour = Int(line[hourRange]), hour < 24 else { return nil }
        let minute: Int = Range(hits[0].range(at: 2), in: line).flatMap { Int(line[$0]) } ?? 0
        let end: Int = hour * 60 + minute + minutes
        if minute > 59 || end >= 24 * 60 { return nil }
        let found: [DateInterval]? = QuickWish.hours("\(line) \(end / 60)h\(end % 60 < 10 ? "0" : "")\(end % 60)", now: now, calendar: calendar)
        return found.flatMap { $0.count == 1 ? $0[0] : nil }
    }

    /// « Il me reste combien d'heures de conduite ? »
    static func answer(_ data: DrivingData, now: Date, calendar: Calendar) -> String {
        let done: Int = doneMinutes(data, now: now)
        let left: Int = leftMinutes(data, now: now)
        let next: String = upcoming(data, now: now).first.map { " Prochaine leçon \(DonneesText.day($0.start, calendar: calendar)) à \(Formatting.clock($0.start, calendar: calendar))." } ?? ""
        if done == 0 { return next.isEmpty ? "Note ta première leçon, je compte la suite." : "La route commence." + next }
        return (left == 0 ? "\(Formatting.duration(minutes: done)) de conduite, le compte est bon." : "\(Formatting.duration(minutes: done)) de conduite, encore \(Formatting.duration(minutes: left)).") + next
    }

    /// « Conduite à 14:00 », pour les questions du genre « la conduite c'est quand ? ».
    static func asBigDays(_ data: DrivingData, now: Date, calendar: Calendar) -> [BigDay] {
        let exam: [BigDay] = data.examDay.map { [BigDay(id: "exam", name: "Examen du permis", date: $0, symbol: "car.fill")] } ?? []
        return exam + upcoming(data, now: now).prefix(1).map { BigDay(id: $0.id, name: "Conduite à \(Formatting.clock($0.start, calendar: calendar))", date: $0.start, symbol: "car.fill") }
    }

    // MARK: Le code et la conduite accompagnée

    /// Dernier jour où le code sert encore.
    static func codeEnd(_ data: DrivingData, calendar: Calendar) -> Date? {
        return data.codeDay.flatMap { calendar.date(byAdding: .year, value: codeYears, to: calendar.startOfDay(for: $0)) }
    }

    /// Le premier jour où l'examen se passe après la conduite accompagnée : un an de volant.
    static func accompaniedEnd(_ data: DrivingData, calendar: Calendar) -> Date? {
        return data.accompaniedFrom.flatMap { calendar.date(byAdding: .year, value: 1, to: calendar.startOfDay(for: $0)) }
    }

    // MARK: Rappels et propositions

    static func lessonText(_ lesson: DrivingLesson, calendar: Calendar) -> String {
        return "\(Formatting.clock(lesson.start, calendar: calendar)) à \(Formatting.clock(lesson.end, calendar: calendar))"
    }

    /// La veille à 18 h.
    static func reminders(_ data: DrivingData, now: Date, calendar: Calendar) -> [ModuleReminder] {
        let list: [ModuleReminder] = upcoming(data, now: now).compactMap { (lesson: DrivingLesson) -> ModuleReminder? in
            guard let eve = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: lesson.start)),
                  let date = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: eve), date > now else { return nil }
            return ModuleReminder(key: lesson.id, date: date, title: "Conduite demain", body: "De \(lessonText(lesson, calendar: calendar)).")
        }
        return Array(list.prefix(6))
    }

    /// Du taf posé sur une leçon se dit tôt : une leçon annulée tard se paie. Sinon, la leçon du jour ou du lendemain.
    static func nudge(_ data: DrivingData, facts: AppFacts, now: Date, calendar: Calendar) -> ModuleNudge? {
        let next: [DrivingLesson] = upcoming(data, now: now)
        for lesson in next {
            guard let shift = clash(lesson, facts: facts, calendar: calendar) else { continue }
            let what: String = shift.activity == .work ? "Ton taf" : "Ton cours"
            return ModuleNudge(id: "driving_licence-clash-\(lesson.id)-\(Int(shift.start.timeIntervalSince1970))", moduleID: moduleID, priority: 74, symbol: "car.fill", tone: .danger,
                               title: "\(what) tombe sur ta conduite", message: "\(DonneesText.dayTitle(lesson.start, calendar: calendar)), \(lessonText(lesson, calendar: calendar))")
        }
        if let lesson = next.first {
            let days: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: lesson.start)).day ?? 9
            if days <= 1 {
                return ModuleNudge(id: "driving_licence-\(lesson.id)-\(days)", moduleID: moduleID, priority: days == 0 ? 76 : 52, symbol: "car.fill", tone: .accent,
                                   title: days == 0 ? "Conduite aujourd'hui" : "Conduite demain", message: lessonText(lesson, calendar: calendar))
            }
            return nil
        }
        if let end = codeEnd(data, calendar: calendar), let limit = calendar.date(byAdding: .month, value: -4, to: end), now >= limit, now < end {
            return ModuleNudge(id: "driving_licence-code-\(Int(end.timeIntervalSince1970))", moduleID: moduleID, priority: 58, symbol: "car.fill", tone: .danger,
                               title: "Ton code expire bientôt", message: "Le \(DonneesText.day(end, calendar: calendar))")
        }
        return nil
    }
}
