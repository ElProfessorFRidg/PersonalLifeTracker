import Foundation

/// Un cours à venir, venu de l'emploi du temps ou du planning.
struct ClassSlot: Equatable {
    let subject: String
    let start: Date
    let end: Date
    let placeUID: UUID?
    var room: String? = nil

    /// « Maths, B204 ».
    var title: String { return room.map { subject + ", " + $0 } ?? subject }
}

/// Ce que les modules École savent en plus des `AppFacts` : leurs propres données, en valeurs simples.
struct EcoleSnapshot: Equatable {
    var examPeriod: ExamPeriod? = nil
    var examSkippedDay: String? = nil
    var breaks: [SchoolBreak] = []
    var zone: SchoolZone? = nil
    var timetable: SchoolTimetable = SchoolTimetable()
    var nightThresholdMinutes: Int = ShortNightRules.defaultThresholdMinutes
    var breakMode: BreakMode = BreakMode.none
    var breakReminderHours: Double = BreaksRules.defaultReminderHours
    /// Pauses par session.
    var breaksBySession: [UUID: [BreakInterval]] = [:]
    var travel: TravelSettings = TravelSettings()
    var budget: ExamBudgetSettings = ExamBudgetSettings()
    /// Conflits cours / travail déjà tranchés par l'utilisateur.
    var decidedConflicts: Set<String> = []
}

enum EcoleClasses {
    static let revisionNote: String = StudySlotsRules.reservedNote

    /// Jour sans cours : férié, ou vacances si le calendrier scolaire est actif.
    static func isOff(_ day: Date, snapshot: EcoleSnapshot, active: Set<String>, calendar: Calendar) -> Bool {
        return offTest(snapshot: snapshot, active: active, calendar: calendar)(day)
    }

    /// La même règle pour beaucoup de jours : les vacances ne sont lues qu'une fois.
    static func offTest(snapshot: EcoleSnapshot, active: Set<String>, calendar: Calendar) -> (Date) -> Bool {
        let isBreak: ((Date) -> Bool)? = active.contains("school_calendar")
            ? SchoolCalendarRules.breakTest(in: snapshot.breaks, zone: snapshot.zone, calendar: calendar) : nil
        return { (day: Date) -> Bool in
            return SchoolCalendarRules.isPublicHoliday(day, calendar: calendar) || (isBreak?(day) ?? false)
        }
    }

    /// Cours des `days` jours à partir du jour de `from`, sans doublon entre emploi du temps et planning.
    static func slots(facts: AppFacts, snapshot: EcoleSnapshot, active: Set<String>,
                      from: Date, days: Int, calendar: Calendar) -> [ClassSlot] {
        var result: [ClassSlot] = []
        var cancelled: [CourseOccurrence] = []
        if active.contains("school_timetable") {
            let list: [CourseOccurrence] = SchoolTimetableRules.occurrences(
                snapshot.timetable, from: from, days: days,
                isOff: offTest(snapshot: snapshot, active: active, calendar: calendar),
                calendar: calendar)
            for o in list {
                if o.isCancelled {
                    cancelled.append(o)
                } else {
                    result.append(ClassSlot(subject: o.subject, start: o.start, end: o.end, placeUID: o.placeUID, room: o.room))
                }
            }
        }
        let start: Date = calendar.startOfDay(for: from)
        let end: Date = calendar.date(byAdding: .day, value: days, to: start) ?? start
        for s in facts.shifts where s.activity == .education && s.note != revisionNote && s.start >= start && s.start < end {
            if result.contains(where: { $0.start == s.start && $0.end == s.end }) { continue }
            if cancelled.contains(where: { $0.start == s.start && $0.end == s.end }) { continue }
            result.append(ClassSlot(subject: s.note.isEmpty ? "Cours" : s.note, start: s.start, end: s.end, placeUID: s.placeID))
        }
        return result.sorted { (a: ClassSlot, b: ClassSlot) -> Bool in return a.start < b.start }
    }

    /// Fins et débuts de journée pour l'alerte nuit courte : taf et cours, prévus ou faits.
    static func nightSlots(facts: AppFacts, classes: [ClassSlot], calendar: Calendar = Calendar.current) -> [ShortNightSlot] {
        var result: [ShortNightSlot] = []
        for s in facts.withoutLeaveShifts(calendar: calendar).shifts where s.activity == .work || (s.activity == .education && s.note != revisionNote) {
            result.append(ShortNightSlot(start: s.start, end: s.end))
        }
        for s in facts.sessions where s.activity == .work || s.activity == .education {
            if let end = s.end { result.append(ShortNightSlot(start: s.start, end: end)) }
        }
        for c in classes {
            result.append(ShortNightSlot(start: c.start, end: c.end))
        }
        return result
    }

    /// Prises de poste et de cours qui ont un lieu.
    static func travelShifts(facts: AppFacts, classes: [ClassSlot], calendar: Calendar = Calendar.current) -> [TravelShift] {
        var result: [TravelShift] = []
        for s in facts.withoutLeaveShifts(calendar: calendar).shifts where s.activity == .work && s.end > s.start {
            guard let place = s.placeID else { continue }
            result.append(TravelShift(id: s.id, start: s.start, end: s.end, placeUID: place, activity: s.activity))
        }
        for c in classes {
            guard let place = c.placeUID else { continue }
            result.append(TravelShift(id: place, start: c.start, end: c.end, placeUID: place, activity: .education))
        }
        return presences(result.sorted { (a: TravelShift, b: TravelShift) -> Bool in return a.start < b.start })
    }

    /// Trou maximal passé sur place : au-delà, tu repars sans doute de chez toi.
    static let stayGap: TimeInterval = 2 * 3600

    /// Une matinée de cours ou deux créneaux d'affilée au même endroit : un seul trajet, donc un seul « Pars maintenant ».
    private static func presences(_ sorted: [TravelShift]) -> [TravelShift] {
        var result: [TravelShift] = []
        for s in sorted {
            if let last = result.last, last.placeUID == s.placeUID, last.activity == s.activity, s.start.timeIntervalSince(last.end) <= stayGap {
                result[result.count - 1] = TravelShift(id: last.id, start: last.start, end: max(last.end, s.end), placeUID: last.placeUID, activity: last.activity)
            } else {
                result.append(s)
            }
        }
        return result
    }
}
