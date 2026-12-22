import SwiftData
import SwiftUI

enum HorStores {
    static var blocks: JSONFileStore<[HorBlock]> { return JSONFileStore<[HorBlock]>(fileName: "module_blocked_periods.json") }
    static var rotation: JSONFileStore<HorRotation> { return JSONFileStore<HorRotation>(fileName: "module_schedule_rotation.json") }
    static var snapshot: JSONFileStore<HorSnapshot?> { return JSONFileStore<HorSnapshot?>(fileName: "module_planning_diff.json") }

    /// Les blocages ne comptent que si le module est actif.
    static func activeBlocks(_ isActive: Bool) -> [HorBlock] {
        return isActive ? blocks.load(defaultValue: []) : []
    }
}

/// Seul endroit où les modules de planning ajoutent ou retirent des créneaux prévus : toujours après confirmation, toujours annulable.
@MainActor
enum HorShiftWriter {
    /// Ajoute les créneaux qui n'existent pas déjà (mêmes début et fin). Renvoie le nombre ajouté, nil si l'écriture échoue.
    @discardableResult
    static func add(_ items: [HorPlanned], source: String, note: String = "", context: ModelContext, undo: UndoCenter?) -> Int? {
        let existing: [PlannedShift] = (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []
        var keys: Set<String> = Set(existing.map { key($0.start, $0.end) })
        var ids: Set<UUID> = []
        for item in items where PlanningRules.validate(start: item.start, end: item.end) == .valid {
            if keys.contains(key(item.start, item.end)) { continue }
            keys.insert(key(item.start, item.end))
            let shift: PlannedShift = PlannedShift(start: item.start, end: item.end, activity: item.activity, source: source, note: note)
            ids.insert(shift.uid)
            context.insert(shift)
        }
        do { try context.save() } catch { context.rollback(); return nil }
        let count: Int = ids.count
        if count > 0 {
            undo?.register(message: count > 1 ? "\(count) créneaux ajoutés" : "Créneau ajouté") {
                let all: [PlannedShift] = (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []
                for shift in all where ids.contains(shift.uid) { context.delete(shift) }
                try? context.save()
            }
        }
        return count
    }

    static func remove(_ ids: Set<UUID>, context: ModelContext, undo: UndoCenter?) {
        let all: [PlannedShift] = (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []
        let targets: [PlannedShift] = all.filter { ids.contains($0.uid) }
        if targets.isEmpty { return }
        let copies: [ShiftFact] = targets.map { (s: PlannedShift) -> ShiftFact in
            return ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: s.placeUID,
                             employerID: s.employerUID, source: s.sourceRaw, note: s.note, createdAt: s.createdAt)
        }
        for shift in targets { context.delete(shift) }
        do { try context.save() } catch { context.rollback(); return }
        undo?.register(message: copies.count > 1 ? "\(copies.count) créneaux retirés" : "Créneau retiré") {
            for c in copies { HorShiftWriter.restore(c, context: context) }
            try? context.save()
        }
    }

    static func restore(_ c: ShiftFact, context: ModelContext) {
        let shift: PlannedShift = PlannedShift(start: c.start, end: c.end, activity: c.activity, placeUID: c.placeID,
                                               employerUID: c.employerID, source: c.source, note: c.note)
        shift.uid = c.id
        shift.createdAt = c.createdAt
        context.insert(shift)
    }

    private static func key(_ start: Date, _ end: Date) -> String {
        return "\(Int(start.timeIntervalSince1970))-\(Int(end.timeIntervalSince1970))"
    }
}

/// État vide commun : sans planning, rien à calculer.
struct HorNoPlanningCard: View {
    let message: String

    var body: some View {
        PLTCard {
            Text(message).font(.subheadline)
            NavigationLink {
                PlanningImportView(week: Date())
            } label: {
                Text("Importer un planning")
            }
            .buttonStyle(.pltPrimary)
        }
    }
}

enum HorText {
    static func span(_ start: Date, _ end: Date) -> String {
        let calendar: Calendar = Calendar.current
        return "\(Formatting.clock(start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar))"
    }

    static func day(_ date: Date) -> String {
        return Formatting.dayTitle(date, calendar: Calendar.current)
    }
}
