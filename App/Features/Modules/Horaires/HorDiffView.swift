import SwiftData
import SwiftUI

/// Ce qui a bougé dans le planning depuis la dernière fois.
struct HorDiffView: View {
    @Environment(\.modelContext) private var context
    @Environment(UndoCenter.self) private var undoCenter: UndoCenter?
    @State private var version: Int = 0

    var body: some View {
        FactsReader { facts in
            HorDiffContent(facts: facts, version: version, onAccept: { accept($0) }, onRevert: { revert($0) })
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
        HorShiftWriter.replace(removing: remove, adding: add, source: "manual", context: context, undo: undoCenter)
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
        content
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
        let known: HorSnapshot = previous ?? current
        let changes: [HorChange] = HorDiffRules.changes(previous: known, current: current, now: Date(), calendar: Calendar.current)
        if changes.isEmpty && known.slots.isEmpty && current.slots.isEmpty {
            PLTHeroScreen(title: "Changements de planning") {
                ToolHeadline("Pas de planning à surveiller")
            } content: {
                HorImportButton()
            }
        } else if changes.isEmpty {
            PLTHeroScreen(title: "Changements de planning") {
                TearOffDay(date: Date(), isChecked: true)
                ToolHeadline("Rien n'a changé")
                PLTHeroCaption("Depuis \(DonneesText.nearDay(known.takenAt, calendar: Calendar.current))")
            } content: {
                EmptyView()
            }
        } else {
            PLTHeroScreen(title: "Changements de planning") {
                PLTHeroFigure("\(changes.count)", suffix: changes.count > 1 ? "changements" : "changement")
                PLTHeroCaption("Depuis \(DonneesText.nearDay(known.takenAt, calendar: Calendar.current))")
            } content: {
                changeList(changes)
            } bar: {
                Button(changes.count > 1 ? "Tout garder" : "Garder") { onAccept(current) }
                    .buttonStyle(.pltPrimary)
                Button("Remettre l'ancien planning") { confirming = true }
                    .buttonStyle(.pltSecondary)
                    .confirmationDialog("Remettre les anciens créneaux dans ton planning ?", isPresented: $confirming, titleVisibility: .visible) {
                        Button("Remettre l'ancien") { onRevert(changes) }
                    }
            }
        }
    }

    private func changeList(_ changes: [HorChange]) -> some View {
        ForEach(changes, id: \.key) { (change: HorChange) in
            HorChangeCard(track: HorChangeTrack(change, calendar: Calendar.current), keep: { keep(change) }, undo: { onRevert([change]) })
        }
    }

    private func keep(_ change: HorChange) {
        let next: HorSnapshot = HorDiffRules.accepting(change, in: previous ?? current)
        HorStores.snapshot.save(next)
        withAnimation(.snappy) { previous = next }
    }
}

private extension HorChange {
    var key: String {
        switch self {
        case .added(let s): return "+\(s.id)"
        case .removed(let s): return "-\(s.id)"
        case .moved(let from, let to): return "\(from.id)>\(to.id)"
        }
    }
}
