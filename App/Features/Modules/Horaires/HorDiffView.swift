import SwiftData
import SwiftUI

struct HorDiffView: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var version: Int = 0

    var body: some View {
        PLTScreen(title: "Changements de planning") {
            FactsReader { facts in
                HorDiffContent(facts: facts, version: version, onAccept: { accept($0) }, onRevert: { revert($0) })
            }
        }
    }

    private func accept(_ current: HorSnapshot) {
        HorStores.snapshot.save(current)
        version += 1
    }

    /// Remet le planning comme dans l'instantané, pour les créneaux qui ont changé.
    private func revert(_ changes: [HorChange]) {
        var remove: Set<UUID> = []
        var add: [HorPlanned] = []
        for change in changes {
            switch change {
            case .added(let s):
                remove.insert(s.id)
            case .removed(let s):
                add.append(plan(s))
            case .moved(let from, let to):
                remove.insert(to.id)
                add.append(plan(from))
            }
        }
        HorShiftWriter.remove(remove, context: context, undo: undoCenter)
        HorShiftWriter.add(add, source: "manual", context: context, undo: undoCenter)
        version += 1
    }

    private func plan(_ s: HorSnapSlot) -> HorPlanned {
        return HorPlanned(start: s.start, end: s.end, activity: ActivityType(rawValue: s.activity) ?? .work)
    }
}

private struct HorDiffContent: View {
    let facts: AppFacts
    let version: Int
    let onAccept: (HorSnapshot) -> Void
    let onRevert: ([HorChange]) -> Void
    @State private var previous: HorSnapshot? = nil
    @State private var confirming: Bool = false

    private var current: HorSnapshot {
        return HorDiffRules.current(shifts: facts.shifts, now: Date(), calendar: Calendar.current)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            content
        }
        .onAppear { load() }
        .onChange(of: version) { load() }
    }

    private func load() {
        let now: HorSnapshot = current
        if let stored = HorStores.snapshot.load(defaultValue: nil) {
            let merged: HorSnapshot = HorDiffRules.absorbingNewWeeks(previous: stored, current: now, calendar: Calendar.current)
            HorStores.snapshot.save(merged)
            previous = merged
        } else {
            HorStores.snapshot.save(now)
            previous = now
        }
    }

    @ViewBuilder
    private var content: some View {
        if let previous = previous {
            let changes: [HorChange] = HorDiffRules.changes(previous: previous, current: current, now: Date(), calendar: Calendar.current)
            if changes.isEmpty {
                PLTEmptyState(symbol: "checkmark", title: "Rien n'a changé",
                              message: "Depuis le \(HorText.day(previous.takenAt)).")
            } else {
                PLTSectionHeader(title: DonneesText.plural(changes.count, "changement", "changements"))
                changeList(changes)
                Button("Accepter") { onAccept(current) }
                    .buttonStyle(.pltPrimary)
                Button("Remettre l'ancien planning") { confirming = true }
                    .buttonStyle(.pltText)
                .confirmationDialog("Remettre les anciens créneaux dans ton planning ?", isPresented: $confirming, titleVisibility: .visible) {
                    Button("Remettre l'ancien") { onRevert(changes) }
                }
            }
        }
    }

    private func changeList(_ changes: [HorChange]) -> some View {
        PLTListGroup {
            ForEach(changes.indices, id: \.self) { i in
                PLTRow(symbol: symbol(changes[i]), tone: tone(changes[i]),
                       title: DonneesText.ordinal(HorDiffRules.describe(changes[i], calendar: Calendar.current)))
            }
        }
    }

    private func symbol(_ change: HorChange) -> String {
        switch change {
        case .added: return "plus"
        case .removed: return "minus"
        case .moved: return "arrow.right"
        }
    }

    private func tone(_ change: HorChange) -> PLTTone {
        switch change {
        case .added: return .accent
        case .removed: return .danger
        case .moved: return .neutral
        }
    }
}
