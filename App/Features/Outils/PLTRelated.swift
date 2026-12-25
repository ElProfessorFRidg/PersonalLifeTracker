import Observation
import SwiftUI

/// La fonction ouverte, pour que son écran propose la suite tout en bas. Un seul écran la prend : pas les feuilles qu'il ouvre.
@Observable
final class RelatedClaim {
    let id: String
    fileprivate(set) var holder: UUID? = nil

    init(_ id: String) { self.id = id }
}

private struct RelatedClaimKey: EnvironmentKey {
    static let defaultValue: RelatedClaim? = nil
}

extension EnvironmentValues {
    var pltRelated: RelatedClaim? {
        get { return self[RelatedClaimKey.self] }
        set { self[RelatedClaimKey.self] = newValue }
    }
}

/// « Et aussi », en bas de l'écran d'une fonction. Vide partout ailleurs.
struct PLTRelated: View {
    @Environment(\.pltRelated) private var claim
    @State private var me: UUID = UUID()

    var body: some View {
        if let claim = claim, !ToolLinks.after(claim.id).isEmpty {
            ZStack {
                if claim.holder == me { RelatedTools(ids: ToolLinks.after(claim.id)) }
            }
            .onAppear { take(claim) }
            .onDisappear { if claim.holder == me { claim.holder = nil } }
            .onChange(of: claim.holder) { (_: UUID?, _: UUID?) in take(claim) }
        }
    }

    private func take(_ claim: RelatedClaim) {
        if claim.holder == nil { claim.holder = me }
    }
}

private struct RelatedTools: View {
    @Environment(ModuleStore.self) private var modules
    @Environment(AppSettings.self) private var settings
    let ids: [String]

    var body: some View {
        FactsReader { (facts: AppFacts) in group(facts) }
    }

    private func group(_ facts: AppFacts) -> some View {
        let shown: [String] = ids.filter { ModuleRegistry.definition(for: $0)?.isAvailable == true }
        let active: Set<String> = Set(ModuleRegistry.all.map { $0.id }.filter { modules.isActive($0) })
        let now: Date = Date()
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PLTSectionHeader(title: "Et aussi")
            PLTListGroup {
                ForEach(shown, id: \.self) { (id: String) in
                    ToolRow(id, value: OutilsCache.value(id, facts: facts, classes: [], active: active, now: now, calendar: Calendar.current,
                                                         money: { settings.privateMoney($0) })?.rowText, isLast: id == shown.last)
                }
            }
        }
        .padding(.top, Theme.Spacing.s)
    }
}
