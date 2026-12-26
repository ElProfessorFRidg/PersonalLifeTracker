import Foundation

/// Un cours qui revient chaque semaine (ou une semaine sur deux). Jour : 1 = lundi ... 7 = dimanche.
struct SchoolCourse: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var subject: String
    var weekday: Int
    var startMinutes: Int
    var endMinutes: Int
    /// "all", "A", "B", "C" ou "D".
    var week: String = "all"
    var placeUID: UUID? = nil
    /// « B204 », « Amphi A ».
    var room: String? = nil
}

struct SchoolTimetable: Codable, Equatable {
    var courses: [SchoolCourse] = []
    /// Un jour ("yyyy-MM-dd") d'une semaine en première position du cycle (la A sans ordre choisi). Nil : pas d'alternance connue.
    var referenceWeekA: String? = nil
    /// Cours annulés : "idDuCours|yyyy-MM-dd".
    var cancelled: [String] = []
    /// Ordre du cycle (0 = A ... 3 = D). Nil : les lettres qui ont des cours, A et B au moins, à tour de rôle.
    var order: [Int]? = nil
    /// Les semaines entièrement sans cours ne comptent pas dans l'alternance. Nil : elles comptent.
    var skipsHolidays: Bool? = nil
}

/// Un cours à une date précise.
struct CourseOccurrence: Equatable, Identifiable {
    let courseID: UUID
    let subject: String
    let start: Date
    let end: Date
    let placeUID: UUID?
    let isCancelled: Bool
    var room: String? = nil
    var id: String { return "\(courseID.uuidString)-\(start.timeIntervalSince1970)" }
}

/// Règles pures de l'emploi du temps scolaire (section 143).
enum SchoolTimetableRules {

    static func isValid(subject: String, startMinutes: Int, endMinutes: Int) -> Bool {
        if subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        return startMinutes >= 0 && endMinutes <= 24 * 60 && endMinutes > startMinutes
    }

    static let letters: [String] = ["A", "B", "C", "D"]

    /// L'ordre réellement suivi.
    static func sequence(_ timetable: SchoolTimetable) -> [Int] {
        let chosen: [Int] = (timetable.order ?? []).filter { letters.indices.contains($0) }
        if !chosen.isEmpty { return chosen }
        let used: Int = timetable.courses.compactMap { letters.firstIndex(of: $0.week) }.max() ?? 1
        return Array(0...max(1, used))
    }

    /// Lettres qui ont des cours mais ne sont nulle part dans le cycle : ces cours n'apparaîtraient jamais.
    static func missingLetters(_ timetable: SchoolTimetable) -> [String] {
        let order: [Int] = sequence(timetable)
        return letters.enumerated().filter { (i: Int, name: String) -> Bool in
            return !order.contains(i) && timetable.courses.contains { $0.week == name }
        }.map { $0.element }
    }

    /// Semaines proposées pour un cours, en plus de « Toutes » : A, B, puis C et D si le cycle les contient.
    static func courseWeeks(_ timetable: SchoolTimetable, current: String) -> [String] {
        let order: [Int] = sequence(timetable)
        return letters.enumerated().filter { (i: Int, name: String) -> Bool in
            return i < 2 || order.contains(i) || name == current
        }.map { $0.element }
    }

    /// Semaine sans aucun cours : fériée ou en vacances du lundi au vendredi.
    static func isEmptyWeek(_ monday: Date, isOff: (Date) -> Bool, calendar: Calendar) -> Bool {
        return (0..<5).allSatisfy { (offset: Int) -> Bool in
            guard let day = calendar.date(byAdding: .day, value: offset, to: monday) else { return false }
            return isOff(day)
        }
    }

    /// Semaines qui comptent entre deux lundis (négatif en arrière). `isOff` nil : toutes comptent.
    private static func countedWeeks(from: Date, to: Date, isOff: ((Date) -> Bool)?, calendar: Calendar) -> Int {
        let weeks: Int = SchoolCalendarRules.daysBetween(from, to, calendar: calendar) / 7
        guard let isOff = isOff else { return weeks }
        let start: Date = weeks >= 0 ? from : to
        var counted: Int = 0
        for offset in 0..<min(abs(weeks), 1040) {
            let monday: Date = PlanningRules.shiftWeek(start, by: offset, calendar: calendar)
            if !isEmptyWeek(monday, isOff: isOff, calendar: calendar) { counted += 1 }
        }
        return weeks >= 0 ? counted : -counted
    }

    /// Position dans un cycle de `count` semaines. Nil sans semaine de référence.
    static func weekPosition(on day: Date, referenceWeekA: String?, count: Int, isOff: ((Date) -> Bool)? = nil,
                             calendar: Calendar) -> Int? {
        guard count > 0, let text = referenceWeekA,
              let reference = SchoolCalendarRules.parseDay(text, calendar: calendar) else { return nil }
        let a: Date = PlanningRules.weekStart(for: reference, calendar: calendar)
        let b: Date = PlanningRules.weekStart(for: day, calendar: calendar)
        return WeekCycleRules.position(weeks: countedWeeks(from: a, to: b, isOff: isOff, calendar: calendar), count: count)
    }

    /// Lettre de la semaine de `day`. Sans ordre : A puis B (les vacances comptent).
    static func weekLetter(on day: Date, referenceWeekA: String?, order: [Int] = [0, 1], isOff: ((Date) -> Bool)? = nil,
                           calendar: Calendar) -> String? {
        guard let position = weekPosition(on: day, referenceWeekA: referenceWeekA, count: order.count,
                                          isOff: isOff, calendar: calendar) else { return nil }
        return WeekCycleRules.letter(order[position])
    }

    /// Position de la semaine de `day` dans le cycle de l'emploi du temps. `isOff` ne sert que si les vacances sont sautées.
    static func position(_ timetable: SchoolTimetable, on day: Date, isOff: (Date) -> Bool, calendar: Calendar) -> Int? {
        let count: Int = sequence(timetable).count
        if timetable.skipsHolidays != true {
            return weekPosition(on: day, referenceWeekA: timetable.referenceWeekA, count: count, calendar: calendar)
        }
        return withoutActuallyEscaping(isOff) { (off: @escaping (Date) -> Bool) -> Int? in
            return weekPosition(on: day, referenceWeekA: timetable.referenceWeekA, count: count, isOff: off, calendar: calendar)
        }
    }

    /// « La semaine de `day` est en position `position` » : le lundi de référence à garder.
    static func anchoring(_ timetable: SchoolTimetable, position: Int, on day: Date, isOff: (Date) -> Bool,
                          calendar: Calendar) -> SchoolTimetable {
        var monday: Date = PlanningRules.weekStart(for: day, calendar: calendar)
        var left: Int = max(0, position)
        var guardRail: Int = 0
        while left > 0 && guardRail < 1040 {
            monday = PlanningRules.shiftWeek(monday, by: -1, calendar: calendar)
            guardRail += 1
            if timetable.skipsHolidays != true || !isEmptyWeek(monday, isOff: isOff, calendar: calendar) { left -= 1 }
        }
        var result: SchoolTimetable = timetable
        result.referenceWeekA = SchoolCalendarRules.dayText(monday, calendar: calendar)
        return result
    }

    /// Change l'ordre ou le saut des vacances sans déplacer la semaine en cours dans le cycle.
    static func keepingPosition(_ timetable: SchoolTimetable, on day: Date, isOff: (Date) -> Bool, calendar: Calendar,
                                _ change: (inout SchoolTimetable) -> Void) -> SchoolTimetable {
        let current: Int? = position(timetable, on: day, isOff: isOff, calendar: calendar)
        var result: SchoolTimetable = timetable
        change(&result)
        guard let current = current else { return result }
        return anchoring(result, position: min(current, sequence(result).count - 1), on: day, isOff: isOff, calendar: calendar)
    }

    /// Après une modification de la semaine type : ce qui disparaît et ce qui apparaît parmi les cours pas encore finis.
    static func changes(before: [CourseOccurrence], after: [CourseOccurrence],
                        now: Date) -> (removed: [CourseOccurrence], added: [CourseOccurrence]) {
        func held(_ list: [CourseOccurrence]) -> [CourseOccurrence] {
            return list.filter { !$0.isCancelled && $0.end > now }
        }
        func same(_ a: CourseOccurrence, _ b: CourseOccurrence) -> Bool {
            return a.start == b.start && a.end == b.end && a.subject == b.subject && a.placeUID == b.placeUID
        }
        let old: [CourseOccurrence] = held(before)
        let new: [CourseOccurrence] = held(after)
        return (removed: old.filter { (o: CourseOccurrence) -> Bool in !new.contains(where: { same($0, o) }) },
                added: new.filter { (n: CourseOccurrence) -> Bool in !old.contains(where: { same($0, n) }) })
    }

    /// Copies des cours d'un jour sur un autre, sans ceux qui y sont déjà (même matière, mêmes heures, même semaine).
    static func copies(of courses: [SchoolCourse], from: Int, to: Int) -> [SchoolCourse] {
        if from == to { return [] }
        let existing: [SchoolCourse] = courses.filter { $0.weekday == to }
        return courses.filter { $0.weekday == from }.compactMap { (c: SchoolCourse) -> SchoolCourse? in
            let present: Bool = existing.contains {
                $0.subject == c.subject && $0.startMinutes == c.startMinutes && $0.endMinutes == c.endMinutes && $0.week == c.week
            }
            if present { return nil }
            var copy: SchoolCourse = c
            copy.id = UUID()
            copy.weekday = to
            return copy
        }
    }

    /// Horaire proposé pour le prochain cours d'un jour : à la suite du dernier, avec la durée du dernier saisi.
    static func suggestedSlot(_ courses: [SchoolCourse], weekday: Int) -> (start: Int, end: Int) {
        let length: Int = courses.last.map { $0.endMinutes - $0.startMinutes } ?? 60
        let latest: Int = courses.filter { $0.weekday == weekday }.map { $0.endMinutes }.max() ?? 8 * 60
        let start: Int = min(latest, 23 * 60)
        return (start: start, end: min(start + max(15, length), 23 * 60 + 59))
    }

    static func cancelKey(courseID: UUID, day: Date, calendar: Calendar) -> String {
        return "\(courseID.uuidString)|\(SchoolCalendarRules.dayText(day, calendar: calendar))"
    }

    /// Cours des `days` jours à partir du jour de `from`. `isOff` : jour sans cours (vacances, férié).
    /// Un cours d'une semaine précise, sans semaine de référence, est montré chaque semaine, pour ne rien cacher.
    static func occurrences(_ timetable: SchoolTimetable, from: Date, days: Int,
                            isOff: (Date) -> Bool, calendar: Calendar) -> [CourseOccurrence] {
        var result: [CourseOccurrence] = []
        let first: Date = calendar.startOfDay(for: from)
        let order: [Int] = sequence(timetable)
        // La lettre est la même toute la semaine : calculée une fois.
        var weekLetters: [Date: Int] = [:]
        for offset in 0..<max(0, days) {
            guard let day = calendar.date(byAdding: .day, value: offset, to: first) else { continue }
            if isOff(day) { continue }
            let weekday: Int = (calendar.component(.weekday, from: day) + 5) % 7 + 1
            let monday: Date = PlanningRules.weekStart(for: day, calendar: calendar)
            if weekLetters[monday] == nil {
                weekLetters[monday] = position(timetable, on: monday, isOff: isOff, calendar: calendar).map { order[$0] }
            }
            let letter: String? = weekLetters[monday].map { WeekCycleRules.letter($0) }
            for c in timetable.courses where c.weekday == weekday {
                if c.week != "all", let letter = letter, c.week != letter { continue }
                guard let start = calendar.date(bySettingHour: c.startMinutes / 60, minute: c.startMinutes % 60, second: 0, of: day),
                      let end = calendar.date(bySettingHour: min(c.endMinutes, 1439) / 60, minute: min(c.endMinutes, 1439) % 60,
                                              second: 0, of: day),
                      end > start else { continue }
                let key: String = cancelKey(courseID: c.id, day: day, calendar: calendar)
                result.append(CourseOccurrence(courseID: c.id, subject: c.subject, start: start, end: end,
                                               placeUID: c.placeUID, isCancelled: timetable.cancelled.contains(key), room: c.room))
            }
        }
        return result.sorted { (a: CourseOccurrence, b: CourseOccurrence) -> Bool in return a.start < b.start }
    }
}
