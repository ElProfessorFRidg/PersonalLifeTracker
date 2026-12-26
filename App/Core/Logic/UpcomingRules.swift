import Foundation

// « Les 7 prochains jours » de l'Accueil : ce que l'app sait déjà des jours qui viennent. Pur : tout entre en paramètre.

/// Un jour de la bande.
struct UpcomingDay: Equatable, Identifiable {
    let day: Date
    let workMinutes: Int
    let studyMinutes: Int
    var holiday: String? = nil
    var isLeave: Bool = false

    var id: Date { return day }
    var isEmpty: Bool { return workMinutes + studyMinutes == 0 && holiday == nil && !isLeave }
}

enum UpcomingKind: Int, Equatable {
    case holiday
    case leave
    case schoolBreak
    case exams
    case payday
    case contractEnd
    case clock
    case bigDay
    case homework
    case driving
    case moment
    case todo
}

/// Une date à ne pas rater : « Noël, férié », « Demain ».
struct UpcomingEvent: Equatable, Identifiable {
    let kind: UpcomingKind
    /// Sert à trier : le premier jour, ou le dernier quand c'est déjà commencé.
    let day: Date
    let title: String
    var detail: String? = nil
    let when: String
    /// Dessin choisi avec la date, nil quand le genre suffit.
    var symbol: String? = nil

    var id: String { return "\(kind.rawValue)-\(day.timeIntervalSince1970)-\(title)" }
}

/// Ce qu'il faut savoir pour remplir la carte.
struct UpcomingInput {
    var now: Date
    var calendar: Calendar
    /// Planning, avec les journées de cours en un bloc.
    var planned: [ShiftFact] = []
    var leaves: [LeaveFact] = []
    /// Taf et cours déjà faits aujourd'hui : une journée sans planning compte aussi.
    var doneWork: Int = 0
    var doneStudy: Int = 0
    /// Vides quand tu n'as pas de cours.
    var breaks: [SchoolBreak] = []
    var zone: SchoolZone? = nil
    var exams: ExamPeriod? = nil
    var payday: Date? = nil
    var contractEnd: Date? = nil
    var bigDays: [BigDay] = []
    var homework: [Homework] = []
    var todos: [Todo] = []
    var lessons: [DrivingLesson] = []
}

enum UpcomingRules {
    static let stripDays: Int = 7
    /// Fériés, congés et vacances.
    static let soonDays: Int = 10
    static let paydayDays: Int = 7
    static let examDays: Int = 14
    static let contractDays: Int = 30
    static let bigDayDays: Int = 14
    static let homeworkDays: Int = 3

    /// Le planning des jours qui viennent seulement : relire deux ans de créneaux pour chaque jour prend du temps.
    private static func near(_ input: UpcomingInput) -> UpcomingInput {
        var i: UpcomingInput = input
        let from: Date = i.now.addingTimeInterval(-2 * 86_400)
        let to: Date = i.now.addingTimeInterval(Double(soonDays + 3) * 86_400)
        i.planned = input.planned.filter { $0.start >= from && $0.start < to }
        return i
    }

    // MARK: Bande

    static func days(_ all: UpcomingInput) -> [UpcomingDay] {
        let i: UpcomingInput = near(all)
        let today: Date = i.calendar.startOfDay(for: i.now)
        return (0..<stripDays).compactMap { (offset: Int) -> UpcomingDay? in
            guard let day = i.calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            let isOff: Bool = i.leaves.contains { covers($0, day, i.calendar) }
            let work: Int = isOff ? 0 : minutes(i.planned, .work, on: day, i.calendar)
            let study: Int = minutes(i.planned, .education, on: day, i.calendar)
            return UpcomingDay(day: day, workMinutes: offset == 0 ? max(work, i.doneWork) : work,
                               studyMinutes: offset == 0 ? max(study, i.doneStudy) : study,
                               holiday: SchoolCalendarRules.holiday(on: day, calendar: i.calendar)?.name, isLeave: isOff)
        }
    }

    /// « Vendredi 25 décembre, Noël, férié, rien de prévu »
    static func spoken(_ item: UpcomingDay, calendar: Calendar) -> String {
        var parts: [String] = [DonneesText.capitalized(DonneesText.day(item.day, calendar: calendar))]
        if let name = item.holiday { parts.append("\(name), férié") }
        if item.isLeave { parts.append("congé") }
        if item.workMinutes > 0 { parts.append("\(ContractHoursText.hours(item.workMinutes)) de taf") }
        if item.studyMinutes > 0 { parts.append("\(ContractHoursText.hours(item.studyMinutes)) de cours") }
        if item.workMinutes + item.studyMinutes == 0 && !item.isLeave { parts.append("rien de prévu") }
        return parts.joined(separator: ", ")
    }

    // MARK: Dates à ne pas rater

    static func events(_ whole: UpcomingInput) -> [UpcomingEvent] {
        let i: UpcomingInput = near(whole)
        let all: [UpcomingEvent] = holidays(i) + leaves(i) + schoolBreaks(i) + single(i)
        return all.sorted { (a: UpcomingEvent, b: UpcomingEvent) -> Bool in
            return a.day == b.day ? a.kind.rawValue < b.kind.rawValue : a.day < b.day
        }
    }

    private static func holidays(_ i: UpcomingInput) -> [UpcomingEvent] {
        let today: Date = i.calendar.startOfDay(for: i.now)
        return (0...soonDays).compactMap { (offset: Int) -> UpcomingEvent? in
            guard let day = i.calendar.date(byAdding: .day, value: offset, to: today),
                  let holiday = SchoolCalendarRules.holiday(on: day, calendar: i.calendar) else { return nil }
            let isOff: Bool = i.leaves.contains { covers($0, day, i.calendar) }
            let shift: ShiftFact? = isOff ? nil : i.planned.first { $0.activity == .work && i.calendar.isDate($0.start, inSameDayAs: day) }
            let detail: String? = shift.map { "Taf \(Formatting.clock($0.start, calendar: i.calendar)) à \(Formatting.clock($0.end, calendar: i.calendar))" }
            return UpcomingEvent(kind: .holiday, day: day, title: "\(holiday.name), férié", detail: detail, when: when(day, i))
        }
    }

    private static func leaves(_ i: UpcomingInput) -> [UpcomingEvent] {
        return i.leaves.compactMap { (leave: LeaveFact) -> UpcomingEvent? in
            return span(.leave, title: leaveTitle(leave.kind), from: leave.startDay, to: leave.endDay, within: soonDays, i)
        }
    }

    /// Vacances en cours : seulement quand la reprise approche, sinon la ligne resterait deux mois l'été.
    private static func schoolBreaks(_ i: UpcomingInput) -> [UpcomingEvent] {
        return SchoolCalendarRules.breaks(i.breaks, zone: i.zone, calendar: i.calendar).compactMap { (item: BreakSpan) -> UpcomingEvent? in
            if days(to: item.start, i) < 0 && days(to: item.end, i) > soonDays { return nil }
            return span(.schoolBreak, title: item.item.name, from: item.start, to: item.end, within: soonDays, i)
        }
    }

    private static func single(_ i: UpcomingInput) -> [UpcomingEvent] {
        var result: [UpcomingEvent] = []
        if let exams = i.exams {
            let name: String = exams.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if let event = span(.exams, title: name.isEmpty ? "Examens" : name, from: exams.startDay, to: exams.endDay, within: examDays, i) {
                result.append(event)
            }
        }
        if let day = i.payday, (0...paydayDays).contains(days(to: day, i)) {
            result.append(UpcomingEvent(kind: .payday, day: i.calendar.startOfDay(for: day), title: "Jour de paie", when: when(day, i)))
        }
        if let day = i.contractEnd, (0...contractDays).contains(days(to: day, i)) {
            result.append(UpcomingEvent(kind: .contractEnd, day: i.calendar.startOfDay(for: day), title: "Fin de contrat", when: when(day, i)))
        }
        // Un jour, une ligne : « 2 devoirs, Maths, Anglais ».
        for (due, list) in Dictionary(grouping: i.homework, by: { i.calendar.startOfDay(for: $0.due) }) where (0...homeworkDays).contains(days(to: due, i)) {
            result.append(UpcomingEvent(kind: .homework, day: due, title: Homeworks.count(list.count), detail: Homeworks.names(list), when: when(due, i)))
        }
        for (day, list) in Dictionary(grouping: i.todos.filter { $0.day != nil }, by: { i.calendar.startOfDay(for: $0.day ?? i.now) }) where (0...homeworkDays).contains(days(to: day, i)) {
            result.append(UpcomingEvent(kind: .todo, day: day, title: list.count == 1 ? list[0].text : Todos.count(list.count),
                                        detail: list.count == 1 ? nil : list.prefix(3).map { $0.text }.joined(separator: ", "), when: when(day, i)))
        }
        for one in Appointments.upcoming(i.planned, now: i.now).prefix(2) where (0...stripDays).contains(days(to: one.start, i)) {
            result.append(UpcomingEvent(kind: .moment, day: i.calendar.startOfDay(for: one.start), title: one.note, detail: Appointments.hours(one.start, one.end, calendar: i.calendar),
                                        when: when(one.start, i)))
        }
        // La prochaine seulement : une ligne par leçon remplirait la carte.
        if let lesson = i.lessons.filter({ $0.end > i.now }).min(by: { $0.start < $1.start }), (0...stripDays).contains(days(to: lesson.start, i)) {
            result.append(UpcomingEvent(kind: .driving, day: i.calendar.startOfDay(for: lesson.start), title: "Conduite", detail: Driving.lessonText(lesson, calendar: i.calendar),
                                        when: when(lesson.start, i)))
        }
        for big in i.bigDays where (0...bigDayDays).contains(days(to: big.date, i)) {
            result.append(UpcomingEvent(kind: .bigDay, day: i.calendar.startOfDay(for: big.date), title: big.name, detail: "Le jour J", when: when(big.date, i),
                                        symbol: BigDays.symbol(big)))
        }
        if let event = clockChange(i) { result.append(event) }
        return result
    }

    /// Passage à l'heure d'été ou d'hiver dans la semaine.
    private static func clockChange(_ i: UpcomingInput) -> UpcomingEvent? {
        let zone: TimeZone = i.calendar.timeZone
        guard let change = zone.nextDaylightSavingTimeTransition(after: i.now), (0..<stripDays).contains(days(to: change, i)) else { return nil }
        let shift: Int = zone.secondsFromGMT(for: change.addingTimeInterval(60)) - zone.secondsFromGMT(for: change.addingTimeInterval(-60))
        if shift == 0 { return nil }
        return UpcomingEvent(kind: .clock, day: i.calendar.startOfDay(for: change), title: "Changement d'heure",
                             detail: shift > 0 ? "Une heure de sommeil en moins" : "Une heure de sommeil en plus", when: when(change, i))
    }

    // MARK: Petits calculs

    /// Une période : son début s'il vient, sa fin si elle est en cours, nil si elle est finie ou trop loin.
    private static func span(_ kind: UpcomingKind, title: String, from: Date, to: Date, within limit: Int, _ i: UpcomingInput) -> UpcomingEvent? {
        let first: Date = i.calendar.startOfDay(for: from)
        let last: Date = i.calendar.startOfDay(for: to)
        let wait: Int = days(to: first, i)
        if days(to: last, i) < 0 || wait > limit { return nil }
        if wait >= 0 {
            let detail: String? = first == last ? nil : "Jusqu'au \(shortDay(last, i.calendar))"
            return UpcomingEvent(kind: kind, day: first, title: title, detail: detail, when: when(first, i))
        }
        let end: String = days(to: last, i) == 0 ? "Dernier jour" : "Jusqu'au \(shortDay(last, i.calendar))"
        return UpcomingEvent(kind: kind, day: last, title: title, when: end)
    }

    /// « Aujourd'hui », « Demain », « Dimanche », puis « Ven. 1er janv. ».
    static func when(_ date: Date, _ i: UpcomingInput) -> String {
        let wait: Int = days(to: date, i)
        if wait <= 0 { return "Aujourd'hui" }
        if wait == 1 { return "Demain" }
        if wait < 7 { return DonneesText.capitalized(DonneesText.weekdays[i.calendar.component(.weekday, from: date) - 1]) }
        return DonneesText.capitalized(DonneesText.ordinal(Formatting.formatter("EEE d MMM", calendar: i.calendar).string(from: date)))
    }

    private static func shortDay(_ date: Date, _ calendar: Calendar) -> String {
        return DonneesText.ordinal(Formatting.formatter("d MMM", calendar: calendar).string(from: date))
    }

    private static func days(to date: Date, _ i: UpcomingInput) -> Int {
        return SchoolCalendarRules.daysBetween(i.now, date, calendar: i.calendar)
    }

    private static func minutes(_ planned: [ShiftFact], _ activity: ActivityType, on day: Date, _ calendar: Calendar) -> Int {
        return planned.filter { $0.activity == activity && calendar.isDate($0.start, inSameDayAs: day) }.reduce(0) { $0 + $1.minutes }
    }

    private static func covers(_ leave: LeaveFact, _ day: Date, _ calendar: Calendar) -> Bool {
        return calendar.startOfDay(for: leave.startDay) <= day && calendar.startOfDay(for: leave.endDay) >= day
    }

    private static func leaveTitle(_ kind: String) -> String {
        switch kind {
        case "paid": return "Congé payé"
        case "unpaid": return "Congé sans solde"
        case "sick": return "Maladie"
        case "accident": return "Accident du taf"
        case "holiday": return "Férié, fermé"
        case "family": return "Absence payée"
        default: return "Congé"
        }
    }
}

/// Petite fête dessinée sur l'Accueil, les jours où tout le monde fait la fête.
enum Fete: CaseIterable {
    case snow, confetti, hearts, petals, eggs, bats, fireworks

    /// Le 31 décembre : l'instant où l'année change. Nil les autres jours.
    static func midnight(after now: Date, calendar: Calendar) -> Date? {
        let c: DateComponents = calendar.dateComponents([.month, .day], from: now)
        guard c.month == 12, c.day == 31 else { return nil }
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
    }

    static func of(_ now: Date, calendar: Calendar) -> Fete? {
        switch FeastKind.today(now, calendar: calendar) {
        case .tree: return .snow
        case .newYear: return .confetti
        case .heart: return .hearts
        case .bouquet, .mayDay: return .petals
        case .easter: return .eggs
        case .pumpkin: return .bats
        case .fireworks: return .fireworks
        default: return nil
        }
    }
}
