import Foundation
import SwiftData

/// Cours du jour, qu'ils viennent du planning ou de l'emploi du temps. Vacances et jours fériés retirés.
@MainActor
enum ClassDayReader {
    static func classes(on day: Date, context: ModelContext, calendar: Calendar = Calendar.current) -> [ClassSlot] {
        let start: Date = calendar.startOfDay(for: day)
        let end: Date = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let query = FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.start >= start && $0.start < end })
        var facts: AppFacts = AppFacts()
        facts.shifts = ((try? context.fetch(query)) ?? []).map { (s: PlannedShift) -> ShiftFact in
            ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: s.placeUID, note: s.note)
        }
        return classes(facts: facts, from: day, days: 1, calendar: calendar)
    }

    /// Le planning avec les journées de cours, pour savoir quand une présence doit finir.
    nonisolated static func planned(facts: AppFacts, from: Date, days: Int, calendar: Calendar) -> [ShiftFact] {
        let start: Date = calendar.startOfDay(for: from)
        return ClassDayRules.planned(facts.shifts, classes: classes(facts: facts, from: start, days: days, calendar: calendar),
                                     from: start, calendar: calendar)
    }

    nonisolated static func classes(facts: AppFacts, from: Date, days: Int, calendar: Calendar) -> [ClassSlot] {
        let active: Set<String> = Set(EcoleModules.ids.filter { ModuleFlag.isEnabled($0) })
        return EcoleClasses.slots(facts: facts, snapshot: EcoleSnapshotLoader.load(), active: active, from: from, days: days, calendar: calendar)
    }

    /// La lettre de la semaine, en cours et au taf. Lue seulement si on la demande.
    nonisolated static func letters(calendar: Calendar) -> WeekLetters {
        return WeekLetters(classes: { (day: Date) -> String? in
            if !ModuleFlag.isEnabled("school_timetable") { return nil }
            let active: Set<String> = Set(EcoleModules.ids.filter { ModuleFlag.isEnabled($0) })
            let snapshot: EcoleSnapshot = EcoleSnapshotLoader.load()
            let isOff: (Date) -> Bool = EcoleClasses.offTest(snapshot: snapshot, active: active, calendar: calendar)
            guard let position = SchoolTimetableRules.position(snapshot.timetable, on: day, isOff: isOff, calendar: calendar) else { return nil }
            return WeekCycleRules.letter(SchoolTimetableRules.sequence(snapshot.timetable)[position])
        }, work: { (day: Date) -> String? in
            if !ModuleFlag.isEnabled("schedule_rotation") { return nil }
            let rotation: HorRotation = HorStores.rotation.load(defaultValue: HorRotation(anchor: day, weeks: []))
            return HorRotationRules.weekIndex(rotation, monday: PlanningRules.weekStart(for: day, calendar: calendar), calendar: calendar).map { WeekCycleRules.letter($0) }
        })
    }
}

extension AppFacts {
    /// Au lycée, la fin prévue est celle du dernier cours : le planning reçoit les journées de cours avant de la chercher.
    func withClassDays(calendar: Calendar) -> AppFacts {
        guard let session = running, session.activity == .education else { return self }
        var result: AppFacts = self
        result.shifts = ClassDayReader.planned(facts: self, from: session.start, days: 1, calendar: calendar)
        return result
    }

    /// Avec les leçons de conduite : on ne révise pas et on ne voit personne à ce moment-là.
    func withLessons() -> AppFacts {
        let lessons: [ShiftFact] = ModuleFlag.isEnabled(Driving.moduleID) ? Driving.shifts(DrivingData.load()) : []
        if lessons.isEmpty { return self }
        var result: AppFacts = self
        result.shifts = (shifts + lessons).sorted { $0.start < $1.start }
        return result
    }

    /// Tout ce qui prend ton temps : leçons, agenda, et les heures bloquées pour autre chose que réviser.
    func withOwnTimes() -> AppFacts {
        var result: AppFacts = withLessons()
        let blocked: [ShiftFact] = HorBlockedRules.ownTimes(HorStores.activeBlocks(ModuleFlag.isEnabled("blocked_periods")), from: Date(), days: 60, calendar: Calendar.current)
        let agenda: [ShiftFact] = AppFacts.agenda()
        if !blocked.isEmpty || !agenda.isEmpty { result.shifts = (result.shifts + blocked + agenda).sorted { $0.start < $1.start } }
        return result
    }

    /// L'agenda de l'iPhone, s'il est branché. Un événement d'une journée ou plus ne prend pas chaque heure.
    static func agenda() -> [ShiftFact] {
        let events: [EchCalendarBusy] = ModuleFlag.isEnabled("calendar_constraints") ? EchStores.calendar.load(defaultValue: EchCalendarState()).busy : []
        return events.filter { $0.end > $0.start && $0.end.timeIntervalSince($0.start) < 12 * 3600 }
            .map { ShiftFact(start: $0.start, end: $0.end, activity: .personal, note: "Agenda") }
    }

    /// Pour dire « rien de noté » : les cours ne comptent que si un lieu de cours est suivi.
    func withTrackedClassDay(_ day: Date, calendar: Calendar) -> AppFacts {
        return places.contains(where: { $0.type == .cours }) ? withClassDays(from: day, days: 1, calendar: calendar) : self
    }

    /// Le planning avec les journées de cours à partir d'un jour : brief, liste avant de partir, résumé de la journée.
    func withClassDays(from day: Date, days: Int, calendar: Calendar) -> AppFacts {
        var result: AppFacts = self
        result.shifts = ClassDayReader.planned(facts: self, from: day, days: days, calendar: calendar)
        return result
    }
}
