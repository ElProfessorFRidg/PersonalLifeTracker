import Foundation

/// Un cours qui revient chaque semaine (ou une semaine sur deux). Jour : 1 = lundi ... 7 = dimanche.
struct SchoolCourse: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var subject: String
    var weekday: Int
    var startMinutes: Int
    var endMinutes: Int
    /// "all", "A" ou "B".
    var week: String = "all"
    var placeUID: UUID? = nil
    /// « B204 », « Amphi A ».
    var room: String? = nil
}

struct SchoolTimetable: Codable, Equatable {
    var courses: [SchoolCourse] = []
    /// Un jour ("yyyy-MM-dd") d'une semaine A. Nil : pas d'alternance connue.
    var referenceWeekA: String? = nil
    /// Cours annulés : "idDuCours|yyyy-MM-dd".
    var cancelled: [String] = []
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

    /// "A" ou "B" selon le nombre de semaines calendaires depuis la semaine de référence (les vacances comptent).
    static func weekLetter(on day: Date, referenceWeekA: String?, calendar: Calendar) -> String? {
        guard let text = referenceWeekA,
              let reference = SchoolCalendarRules.parseDay(text, calendar: calendar) else { return nil }
        let a: Date = PlanningRules.weekStart(for: reference, calendar: calendar)
        let b: Date = PlanningRules.weekStart(for: day, calendar: calendar)
        let weeks: Int = SchoolCalendarRules.daysBetween(a, b, calendar: calendar) / 7
        return abs(weeks) % 2 == 0 ? "A" : "B"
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
    /// Une semaine A/B sans semaine de référence montre les deux, pour ne rien cacher.
    static func occurrences(_ timetable: SchoolTimetable, from: Date, days: Int,
                            isOff: (Date) -> Bool, calendar: Calendar) -> [CourseOccurrence] {
        var result: [CourseOccurrence] = []
        let first: Date = calendar.startOfDay(for: from)
        for offset in 0..<max(0, days) {
            guard let day = calendar.date(byAdding: .day, value: offset, to: first) else { continue }
            if isOff(day) { continue }
            let weekday: Int = (calendar.component(.weekday, from: day) + 5) % 7 + 1
            let letter: String? = weekLetter(on: day, referenceWeekA: timetable.referenceWeekA, calendar: calendar)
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
