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
    static func planned(facts: AppFacts, from: Date, days: Int, calendar: Calendar) -> [ShiftFact] {
        let start: Date = calendar.startOfDay(for: from)
        return ClassDayRules.planned(facts.shifts, classes: classes(facts: facts, from: start, days: days, calendar: calendar),
                                     from: start, calendar: calendar)
    }

    static func classes(facts: AppFacts, from: Date, days: Int, calendar: Calendar) -> [ClassSlot] {
        let active: Set<String> = Set(EcoleModules.ids.filter { ModuleFlag.isEnabled($0) })
        return EcoleClasses.slots(facts: facts, snapshot: EcoleSnapshotLoader.load(), active: active, from: from, days: days, calendar: calendar)
    }
}

extension AppFacts {
    /// Au lycée, la fin prévue est celle du dernier cours : le planning reçoit les journées de cours avant de la chercher.
    @MainActor
    func withClassDays(calendar: Calendar) -> AppFacts {
        guard let session = running, session.activity == .education else { return self }
        var result: AppFacts = self
        result.shifts = ClassDayReader.planned(facts: self, from: session.start, days: 1, calendar: calendar)
        return result
    }
}
