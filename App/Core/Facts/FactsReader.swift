import SwiftUI
import SwiftData

/// Lit la base et donne une photographie `AppFacts` à son contenu. À utiliser dans tous les écrans de modules.
struct FactsReader<Content: View>: View {
    @Environment(AppSettings.self) private var settings
    @Query(sort: \WorkSession.startDate) private var sessions: [WorkSession]
    @Query private var places: [Place]
    @Query(sort: \PlannedShift.start) private var shifts: [PlannedShift]
    @Query private var employers: [Employer]
    @Query private var contracts: [Contract]
    @Query private var rates: [PayRate]
    @Query(sort: \LeaveEntry.startDay) private var leaves: [LeaveEntry]
    private let content: (AppFacts) -> Content

    init(@ViewBuilder content: @escaping (AppFacts) -> Content) {
        self.content = content
    }

    var body: some View {
        content(facts)
    }

    private var facts: AppFacts {
        var f: AppFacts = AppFacts()
        f.base = settings.calculationBase
        f.sessions = sessions.map { (s: WorkSession) -> SessionFact in
            return SessionFact(id: s.uid, activity: s.activity, start: s.startDate, end: s.endDate,
                               chosenStart: s.chosenStart, chosenEnd: s.chosenEnd, source: s.source,
                               isConfirmed: s.isConfirmed, note: s.note, placeID: s.place?.uid, placeName: s.place?.name)
        }
        f.places = places.map { (p: Place) -> PlaceFact in
            return PlaceFact(id: p.uid, name: p.name, type: p.type, latitude: p.latitude, longitude: p.longitude,
                             radius: p.radius, address: p.address)
        }
        f.shifts = shifts.map { (s: PlannedShift) -> ShiftFact in
            return ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: s.placeUID,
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
        return f
    }
}
