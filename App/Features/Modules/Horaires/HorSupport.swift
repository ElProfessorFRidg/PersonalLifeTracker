import SwiftData
import SwiftUI

enum HorStores {
    /// Date de réception du planning par semaine (clé du lundi). 0 : effacée par l'utilisateur.
    static var received: JSONFileStore<[String: Double]> { return JSONFileStore<[String: Double]>(fileName: "module_notice_check.json") }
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
        var fresh: [PlannedShift] = []
        for item in items where PlanningRules.validate(start: item.start, end: item.end) == .valid {
            if keys.contains(key(item.start, item.end)) { continue }
            keys.insert(key(item.start, item.end))
            let shift: PlannedShift = PlannedShift(start: item.start, end: item.end, activity: item.activity, source: source,
                                                   note: item.note.isEmpty ? note : item.note)
            ids.insert(shift.uid)
            fresh.append(shift)
        }
        PlanningJobs.assign(fresh, context: context)
        for shift in fresh { context.insert(shift) }
        do { try context.save() } catch { context.rollback(); return nil }
        let count: Int = ids.count
        PastPlanning.sync(in: context)
        if count > 0 {
            undo?.register(message: count > 1 ? "\(count) créneaux ajoutés" : "Créneau ajouté") {
                let all: [PlannedShift] = (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []
                for shift in all where ids.contains(shift.uid) { context.delete(shift) }
                context.saveOrReport()
                PastPlanning.sync(in: context, dropsOrphans: true)
            }
        }
        return count
    }

    static func remove(_ ids: Set<UUID>, context: ModelContext, undo: UndoCenter?) {
        let all: [PlannedShift] = (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []
        let targets: [PlannedShift] = all.filter { ids.contains($0.uid) }
        if targets.isEmpty { return }
        let copies: [ShiftFact] = targets.map { fact($0) }
        for shift in targets { context.delete(shift) }
        do { try context.save() } catch { context.rollback(); return }
        PastPlanning.sync(in: context, dropsOrphans: true)
        undo?.register(message: copies.count > 1 ? "\(copies.count) créneaux retirés" : "Créneau retiré") {
            for c in copies { HorShiftWriter.restore(c, context: context) }
            context.saveOrReport()
            PastPlanning.sync(in: context)
        }
    }

    /// Retire et ajoute en une fois, avec une seule annulation. Faux si l'écriture échoue.
    @discardableResult
    static func replace(removing ids: Set<UUID>, adding items: [HorPlanned], source: String,
                        context: ModelContext, undo: UndoCenter?) -> Bool {
        let all: [PlannedShift] = (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []
        let targets: [PlannedShift] = all.filter { ids.contains($0.uid) }
        let copies: [ShiftFact] = targets.map { fact($0) }
        for shift in targets { context.delete(shift) }
        var keys: Set<String> = Set(all.filter { !ids.contains($0.uid) }.map { key($0.start, $0.end) })
        var added: Set<UUID> = []
        for item in items where PlanningRules.validate(start: item.start, end: item.end) == .valid {
            if keys.contains(key(item.start, item.end)) { continue }
            keys.insert(key(item.start, item.end))
            let shift: PlannedShift = PlannedShift(start: item.start, end: item.end, activity: item.activity, source: source)
            added.insert(shift.uid)
            context.insert(shift)
        }
        do { try context.save() } catch { context.rollback(); return false }
        PastPlanning.sync(in: context, dropsOrphans: true)
        if copies.isEmpty && added.isEmpty { return true }
        undo?.register(message: "Planning remis") {
            let now: [PlannedShift] = (try? context.fetch(FetchDescriptor<PlannedShift>())) ?? []
            for shift in now where added.contains(shift.uid) { context.delete(shift) }
            for c in copies { HorShiftWriter.restore(c, context: context) }
            context.saveOrReport()
            PastPlanning.sync(in: context, dropsOrphans: true)
        }
        return true
    }

    private static func fact(_ s: PlannedShift) -> ShiftFact {
        return ShiftFact(id: s.uid, start: s.start, end: s.end, activity: s.activity, placeID: s.placeUID,
                         employerID: s.employerUID, source: s.sourceRaw, note: s.note, createdAt: s.createdAt)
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

/// État vide commun : sans planning, rien à calculer. Le constat est dans la tête d'écran, ici l'action.
struct HorImportButton: View {
    var body: some View {
        NavigationLink {
            PlanningImportView(week: Date())
        } label: {
            Text("Importer un planning")
        }
        .buttonStyle(.pltPrimary)
    }
}

/// Une semaine type dessinée : un bloc arrondi par créneau, sept colonnes. Lecture seule.
struct HorMiniWeek: View {
    @Environment(\.palette) private var palette
    let slots: [HorSlot]

    private let letters: [String] = ["L", "M", "M", "J", "V", "S", "D"]
    private let height: CGFloat = 112

    var body: some View {
        let first: Int = min(8 * 60, slots.map { $0.startMinutes }.min() ?? 8 * 60)
        let last: Int = min(1440, max(20 * 60, slots.map { $0.endMinutes }.max() ?? 20 * 60))
        return HStack(alignment: .top, spacing: 6) {
            ForEach(letters.indices, id: \.self) { (day: Int) in
                column(day, first: first, span: CGFloat(max(1, last - first)))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(slots.isEmpty ? "Repos" : HorPatternRules.describe(slots, separator: ". "))
    }

    private func column(_ day: Int, first: Int, span: CGFloat) -> some View {
        let mine: [HorSlot] = slots.filter { $0.day == day }
        return VStack(spacing: Theme.Spacing.xs) {
            Text(letters[day])
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.textSecondary)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
                    .fill(palette.fill.opacity(0.45))
                ForEach(mine, id: \.self) { (slot: HorSlot) in
                    block(slot, first: first, span: span)
                }
            }
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
        }
        .frame(maxWidth: .infinity)
    }

    private func block(_ slot: HorSlot, first: Int, span: CGFloat) -> some View {
        let tone: PLTTone = (ActivityType(rawValue: slot.activity) ?? .work).tone
        let top: CGFloat = CGFloat(slot.startMinutes - first) / span * height
        let size: CGFloat = CGFloat(min(slot.endMinutes, 1440) - slot.startMinutes) / span * height
        return RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
            .fill(tone.chart(palette))
            .frame(height: max(8, size))
            .offset(y: top)
    }
}

enum HorText {
    static func span(_ start: Date, _ end: Date) -> String {
        let calendar: Calendar = Calendar.current
        return "\(Formatting.clock(start, calendar: calendar)) à \(Formatting.clock(end, calendar: calendar))"
    }

    static func week(_ monday: Date) -> String {
        return DonneesText.weekTitle(monday, calendar: Calendar.current)
    }

    static func day(_ date: Date) -> String {
        return DonneesText.dayTitle(date, calendar: Calendar.current)
    }
}

extension AppFacts {
    /// Sans les sessions à confirmer : elles ne comptent dans aucun total affiché.
    var confirmedOnly: AppFacts {
        var copy: AppFacts = self
        copy.sessions = sessions.filter { $0.isConfirmed }
        return copy
    }
}

/// Choix de semaine partagé par les écrans de planning.
struct HorWeekPicker: View {
    @Binding var offset: Int

    var body: some View {
        Picker("Semaine", selection: $offset) {
            Text("Cette semaine").tag(0)
            Text("La prochaine").tag(1)
            Text("Dans 2 sem.").tag(2)
        }
        .pickerStyle(.segmented)
    }
}
