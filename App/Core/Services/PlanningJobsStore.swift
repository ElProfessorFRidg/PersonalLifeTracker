import Foundation
import SwiftData

extension PlanningJobs {
    /// Donne leur job à des créneaux de taf qu'on vient de créer. Un seul job, ou un doute : rien ne change.
    @MainActor
    static func assign(_ shifts: [PlannedShift], context: ModelContext, now: Date = Date(), calendar: Calendar = Calendar.current) {
        let work: [PlannedShift] = shifts.filter { $0.activity == .work && $0.end > $0.start }
        guard !work.isEmpty, ((try? context.fetchCount(FetchDescriptor<Contract>())) ?? 0) > 1,
              let facts = try? FactsBuilder.load(context: context, base: AppSettings().calculationBase) else { return }
        let jobs: [PlanningJob] = of(facts, now: now, calendar: calendar)
        if jobs.count < 2 { return }
        for shift in work {
            guard let own = guess(shift.note, slots: [DateInterval(start: shift.start, end: shift.end)], jobs: jobs, calendar: calendar) else { continue }
            shift.employerUID = own.id
            shift.placeUID = own.places.first
        }
    }
}
