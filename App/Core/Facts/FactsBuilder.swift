import Foundation
import SwiftData

/// La photographie des données, pour les écrans (`FactsReader`) et pour Siri, qui n'a pas de vue.
@MainActor
enum FactsBuilder {
    static func load(context: ModelContext, base: CalculationBase) throws -> AppFacts {
        return build(base: base,
                     sessions: try context.fetch(FetchDescriptor<WorkSession>(sortBy: [SortDescriptor(\.startDate)])),
                     places: try context.fetch(FetchDescriptor<Place>()),
                     shifts: try context.fetch(FetchDescriptor<PlannedShift>(sortBy: [SortDescriptor(\.start)])),
                     employers: try context.fetch(FetchDescriptor<Employer>()),
                     contracts: try context.fetch(FetchDescriptor<Contract>()),
                     rates: try context.fetch(FetchDescriptor<PayRate>()),
                     leaves: try context.fetch(FetchDescriptor<LeaveEntry>(sortBy: [SortDescriptor(\.startDay)])))
    }

    static func build(base: CalculationBase, sessions: [WorkSession], places: [Place], shifts: [PlannedShift], employers: [Employer],
                      contracts: [Contract], rates: [PayRate], leaves: [LeaveEntry]) -> AppFacts {
        var f: AppFacts = AppFacts()
        f.base = base
        f.payRules = .app
        let unpaid: [UUID: [BreakInterval]] = UnpaidBreaks.bySession()
        f.sessions = sessions.map { (s: WorkSession) -> SessionFact in
            return SessionFact(id: s.uid, activity: s.activity, start: s.startDate, end: s.endDate.map { max(s.startDate, $0) },
                               chosenStart: s.chosenStart, chosenEnd: s.chosenEnd, source: s.source,
                               isConfirmed: s.isConfirmed, note: s.note, placeID: s.place?.uid, placeName: s.place?.name,
                               unpaid: unpaid[s.uid] ?? [], hasDoubt: s.hasUnresolvedDoubt)
        }
        f.places = places.map { (p: Place) -> PlaceFact in
            return PlaceFact(id: p.uid, name: p.name, type: p.type, latitude: p.latitude, longitude: p.longitude,
                             radius: p.radius, address: p.address)
        }
        f.shifts = shifts.map { (s: PlannedShift) -> ShiftFact in
            // Une sauvegarde abîmée peut rendre une fin avant le début : un intervalle à l'envers fermerait l'app.
            return ShiftFact(id: s.uid, start: s.start, end: max(s.start, s.end), activity: s.activity, placeID: s.placeUID,
                             employerID: s.employerUID, source: s.sourceRaw, note: s.note, createdAt: s.createdAt)
        }
        f.employers = employers.map { (e: Employer) -> EmployerFact in
            return EmployerFact(id: e.uid, name: e.name, conventionID: e.conventionID)
        }
        f.contracts = contracts.map { (c: Contract) -> ContractFact in
            return ContractFact(id: c.uid, kind: c.kind, start: c.startDate, end: c.endDate, weeklyHours: c.weeklyHours,
                                hourlyGross: c.hourlyGrossRate, trialEnd: c.trialEndDate, employerID: c.employer?.uid,
                                employerName: c.employer?.name, placeIDs: c.placeUIDs)
        }
        f.rates = rates.map { (r: PayRate) -> RateFact in
            return RateFact(contractID: r.contractUID, effective: r.effectiveDate, hourlyGross: r.hourlyGross)
        }
        f.leaves = leaves.map { (l: LeaveEntry) -> LeaveFact in
            return LeaveFact(id: l.uid, startDay: l.startDay, endDay: l.endDay, kind: l.kindRaw, employerID: l.employerUID, note: l.note)
        }
        return f.withShiftPlaces()
    }
}

extension FetchDescriptor where T == WorkSession {
    /// Les dernières sessions seulement, sans relire l'historique.
    static func latest(_ count: Int) -> FetchDescriptor<WorkSession> {
        var query: FetchDescriptor<WorkSession> = FetchDescriptor<WorkSession>(sortBy: [SortDescriptor(\.startDate, order: .reverse)])
        query.fetchLimit = count
        return query
    }

    /// Celles qui touchent cette période, plus celle qui tourne encore. Une session finie dedans a pu commencer un peu avant.
    static func near(_ span: DateInterval) -> FetchDescriptor<WorkSession> {
        let from: Date = span.start.addingTimeInterval(-7 * 86_400)
        let to: Date = span.end
        return FetchDescriptor<WorkSession>(predicate: #Predicate<WorkSession> { $0.startDate < to && ($0.startDate > from || $0.endDate == nil) },
                                            sortBy: [SortDescriptor(\.startDate)])
    }
}

extension FetchDescriptor where T == PlannedShift {
    /// Les créneaux à partir de cette date, dans l'ordre. Deux ans d'historique n'aident pas à régler une heure.
    static func since(_ date: Date) -> FetchDescriptor<PlannedShift> {
        return FetchDescriptor<PlannedShift>(predicate: #Predicate<PlannedShift> { $0.start > date }, sortBy: [SortDescriptor(\.start)])
    }
}
