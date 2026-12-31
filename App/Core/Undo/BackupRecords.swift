import Foundation
import SwiftData

/// Copies de valeurs et reconstruction des modèles ajoutés au format 2 (contrats, planning, congés, journal).
enum BackupRecords {
    // MARK: Lecture

    static func fill(_ document: inout ExportDocument, context: ModelContext) throws {
        let employers: [Employer] = try context.fetch(FetchDescriptor<Employer>())
        document.employers = employers.map { (e: Employer) -> ExportedEmployer in
            return ExportedEmployer(uid: e.uid.uuidString, name: e.name, colorHex: e.colorHex,
                                    conventionID: e.conventionID, createdAt: e.createdAt)
        }
        let contracts: [Contract] = try context.fetch(FetchDescriptor<Contract>())
        document.contracts = contracts.map { (c: Contract) -> ExportedContract in
            return ExportedContract(uid: c.uid.uuidString, kind: c.kindRaw, start: c.startDate, end: c.endDate,
                                    weeklyHours: c.weeklyHours, hourlyGross: c.hourlyGrossRate, trialEnd: c.trialEndDate,
                                    employerUID: c.employer?.uid.uuidString, placeUIDs: c.placeUIDs.map { $0.uuidString },
                                    createdAt: c.createdAt)
        }
        let rates: [PayRate] = try context.fetch(FetchDescriptor<PayRate>())
        document.rates = rates.map { (r: PayRate) -> ExportedRate in
            return ExportedRate(uid: r.uid.uuidString, contractUID: r.contractUID.uuidString, effective: r.effectiveDate,
                                hourlyGross: r.hourlyGross, note: r.note)
        }
        let shifts: [PlannedShift] = try context.fetch(FetchDescriptor<PlannedShift>())
        document.shifts = shifts.map { (s: PlannedShift) -> ExportedShift in
            return ExportedShift(uid: s.uid.uuidString, start: s.start, end: s.end, activity: s.activityRaw,
                                 placeUID: s.placeUID?.uuidString, employerUID: s.employerUID?.uuidString,
                                 source: s.sourceRaw, note: s.note, createdAt: s.createdAt)
        }
        let leaves: [LeaveEntry] = try context.fetch(FetchDescriptor<LeaveEntry>())
        document.leaves = leaves.map { (l: LeaveEntry) -> ExportedLeave in
            return ExportedLeave(uid: l.uid.uuidString, startDay: l.startDay, endDay: l.endDay, kind: l.kindRaw,
                                 note: l.note, employerUID: l.employerUID?.uuidString, createdAt: l.createdAt)
        }
    }

    static func fillJournal(_ document: inout ExportDocument, context: ModelContext) throws {
        let events: [DetectionEvent] = try context.fetch(FetchDescriptor<DetectionEvent>())
        document.events = events.map { (e: DetectionEvent) -> ExportedEvent in
            return ExportedEvent(uid: e.uid.uuidString, date: e.date, kind: e.kindRaw, placeName: e.placeName,
                                 placeUID: e.placeUID?.uuidString, detail: e.detail, accuracy: e.accuracyMeters)
        }
        let samples: [PlaceSample] = try context.fetch(FetchDescriptor<PlaceSample>())
        document.samples = samples.map { (s: PlaceSample) -> ExportedSample in
            return ExportedSample(uid: s.uid.uuidString, placeUID: s.placeUID.uuidString, date: s.date, latitude: s.latitude,
                                  longitude: s.longitude, accuracy: s.horizontalAccuracy, kind: s.kindRaw)
        }
    }

    // MARK: Écriture (sans enregistrer : l'appelant fait `save` ou `rollback`)

    static func replace(with document: ExportDocument, context: ModelContext) throws {
        // Employeurs et contrats vont ensemble : supprimer un employeur supprime ses contrats en cascade.
        if let employers = document.employers, let contracts = document.contracts {
            try replaceEmployment(employers: employers, contracts: contracts, context: context)
        }
        if let rates = document.rates { try replaceRates(rates, context: context) }
        if let shifts = document.shifts { try replaceShifts(shifts, context: context) }
        if let leaves = document.leaves { try replaceLeaves(leaves, context: context) }
        if let events = document.events { try replaceEvents(events, context: context) }
        if let samples = document.samples { try replaceSamples(samples, context: context) }
    }

    private static func replaceEmployment(employers: [ExportedEmployer], contracts: [ExportedContract], context: ModelContext) throws {
        let oldContracts: [Contract] = try context.fetch(FetchDescriptor<Contract>())
        for c in oldContracts { context.delete(c) }
        let oldEmployers: [Employer] = try context.fetch(FetchDescriptor<Employer>())
        for e in oldEmployers { context.delete(e) }
        var byUID: [String: Employer] = [:]
        for item in employers {
            let employer: Employer = Employer(name: item.name)
            employer.uid = UUID(uuidString: item.uid) ?? UUID()
            employer.colorHex = item.colorHex
            employer.conventionID = item.conventionID
            employer.createdAt = item.createdAt
            context.insert(employer)
            byUID[item.uid] = employer
        }
        for item in contracts {
            let contract: Contract = Contract(kind: ContractKind(rawValue: item.kind) ?? .autre, startDate: item.start,
                                              endDate: item.end, weeklyHours: item.weeklyHours, employer: nil)
            contract.uid = UUID(uuidString: item.uid) ?? UUID()
            contract.kindRaw = item.kind
            contract.hourlyGrossRate = item.hourlyGross
            contract.trialEndDate = item.trialEnd
            contract.placeUIDs = item.placeUIDs.compactMap { UUID(uuidString: $0) }
            contract.createdAt = item.createdAt
            context.insert(contract)
            if let employerUID = item.employerUID { contract.employer = byUID[employerUID] }
        }
    }

    private static func replaceRates(_ items: [ExportedRate], context: ModelContext) throws {
        let old: [PayRate] = try context.fetch(FetchDescriptor<PayRate>())
        for r in old { context.delete(r) }
        for item in items {
            guard let contractUID = UUID(uuidString: item.contractUID) else { continue }
            let rate: PayRate = PayRate(contractUID: contractUID, effectiveDate: item.effective,
                                        hourlyGross: item.hourlyGross, note: item.note)
            rate.uid = UUID(uuidString: item.uid) ?? UUID()
            context.insert(rate)
        }
    }

    private static func replaceShifts(_ items: [ExportedShift], context: ModelContext) throws {
        let old: [PlannedShift] = try context.fetch(FetchDescriptor<PlannedShift>())
        for s in old { context.delete(s) }
        for item in items {
            let shift: PlannedShift = PlannedShift(start: item.start, end: max(item.start, item.end),
                                                   activity: ActivityType(rawValue: item.activity) ?? .unknown,
                                                   placeUID: item.placeUID.flatMap { UUID(uuidString: $0) },
                                                   employerUID: item.employerUID.flatMap { UUID(uuidString: $0) },
                                                   source: item.source, note: item.note)
            shift.uid = UUID(uuidString: item.uid) ?? UUID()
            shift.activityRaw = item.activity
            shift.createdAt = item.createdAt
            context.insert(shift)
        }
    }

    private static func replaceLeaves(_ items: [ExportedLeave], context: ModelContext) throws {
        let old: [LeaveEntry] = try context.fetch(FetchDescriptor<LeaveEntry>())
        for l in old { context.delete(l) }
        for item in items {
            let leave: LeaveEntry = LeaveEntry(startDay: item.startDay, endDay: item.endDay, kindRaw: item.kind, note: item.note,
                                               employerUID: item.employerUID.flatMap { UUID(uuidString: $0) })
            leave.uid = UUID(uuidString: item.uid) ?? UUID()
            leave.createdAt = item.createdAt
            context.insert(leave)
        }
    }

    private static func replaceEvents(_ items: [ExportedEvent], context: ModelContext) throws {
        let old: [DetectionEvent] = try context.fetch(FetchDescriptor<DetectionEvent>())
        for e in old { context.delete(e) }
        for item in items {
            let event: DetectionEvent = DetectionEvent(kind: .monitoringFailed, date: item.date, placeName: item.placeName,
                                                       placeUID: item.placeUID.flatMap { UUID(uuidString: $0) },
                                                       detail: item.detail, accuracyMeters: item.accuracy)
            event.uid = UUID(uuidString: item.uid) ?? UUID()
            event.kindRaw = item.kind
            context.insert(event)
        }
    }

    private static func replaceSamples(_ items: [ExportedSample], context: ModelContext) throws {
        let old: [PlaceSample] = try context.fetch(FetchDescriptor<PlaceSample>())
        for s in old { context.delete(s) }
        for item in items {
            guard let placeUID = UUID(uuidString: item.placeUID) else { continue }
            let sample: PlaceSample = PlaceSample(placeUID: placeUID, date: item.date, latitude: item.latitude,
                                                  longitude: item.longitude, horizontalAccuracy: item.accuracy, kind: .arrival)
            sample.uid = UUID(uuidString: item.uid) ?? UUID()
            sample.kindRaw = item.kind
            context.insert(sample)
        }
    }
}
