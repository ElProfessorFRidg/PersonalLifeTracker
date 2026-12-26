import Foundation
import SwiftData

/// Rassemble ce que l'app sait des horaires : taf prévu, cours prévus, vacances scolaires, congés. Aucune écriture.
@MainActor
enum SchedulePlaceLoader {
    static func load(context: ModelContext, defaults: UserDefaults, timetable: SchoolTimetable, bundledBreaks: [SchoolBreak],
                     now: Date, calendar: Calendar) -> SchedulePlaceContext {
        let from: Date = now.addingTimeInterval(-PlaceDiscoveryRules.history)
        let to: Date = now.addingTimeInterval(7 * 86400)
        let descriptor: FetchDescriptor<PlannedShift> = FetchDescriptor<PlannedShift>(
            predicate: #Predicate<PlannedShift> { (s: PlannedShift) -> Bool in return s.end > from && s.start < to })
        let shifts: [PlannedShift] = (try? context.fetch(descriptor)) ?? []
        let leaves: [LeaveEntry] = (try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? []
        let hasTimetable: Bool = ModuleStore.isActive("school_timetable", in: defaults)
        let store: SchoolCalendarStore = SchoolCalendarStore(defaults: defaults)
        // Les dates des vacances sont lues une fois, pas à chaque jour testé.
        let breaks: [BreakSpan] = SchoolCalendarRules.breaks(bundledBreaks + store.userBreaks(), zone: store.zone, calendar: calendar)
        let isBreak: (Date) -> Bool = { (date: Date) -> Bool in
            let day: Date = calendar.startOfDay(for: date)
            return breaks.contains { day >= $0.start && day <= $0.end }
        }

        var result: SchedulePlaceContext = SchedulePlaceContext()
        result.shifts = shifts.filter { (s: PlannedShift) -> Bool in return s.activity == .work }.map { (s: PlannedShift) -> SchedulePlaceShift in
            return SchedulePlaceShift(id: s.uid, start: s.start, end: s.end, placeUID: s.placeUID, employerUID: s.employerUID)
        }.sorted { (a: SchedulePlaceShift, b: SchedulePlaceShift) -> Bool in return a.start < b.start }

        var classes: [DateInterval] = shifts.filter { (s: PlannedShift) -> Bool in
            return s.activity == .education && s.note != StudySlotsRules.reservedNote && s.end > s.start
        }.map { (s: PlannedShift) -> DateInterval in return DateInterval(start: s.start, end: s.end) }
        if hasTimetable {
            let days: Int = Int(PlaceDiscoveryRules.history / 86400) + 1
            let list: [CourseOccurrence] = SchoolTimetableRules.occurrences(
                timetable, from: from, days: days,
                isOff: { (d: Date) -> Bool in
                    return SchoolCalendarRules.isPublicHoliday(d, calendar: calendar) || isBreak(d)
                }, calendar: calendar)
            for course in list where !course.isCancelled { classes.append(DateInterval(start: course.start, end: course.end)) }
        }
        result.classDays = SchedulePlaceRules.classDays(classes, calendar: calendar)

        if hasTimetable || ModuleStore.isActive("school_calendar", in: defaults) {
            var day: Date = calendar.startOfDay(for: from)
            while day <= now {
                let weekday: Int = calendar.component(.weekday, from: day)
                if weekday != 1 && weekday != 7 && isBreak(day) {
                    result.breakDays.insert(day)
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        result.absences = leaves.compactMap { (leave: LeaveEntry) -> DateInterval? in
            let start: Date = calendar.startOfDay(for: leave.startDay)
            guard let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: leave.endDay)), end > start else { return nil }
            return DateInterval(start: start, end: end)
        }
        return result
    }
}
