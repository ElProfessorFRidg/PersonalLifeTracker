import SwiftUI

/// « À savoir » : les messages les plus utiles des modules actifs, deux au plus, le reste derrière « Tout voir ».
struct NudgesSection: View {
    /// Modules dont l'Accueil dit déjà la même chose.
    var hiddenModules: Set<String> = []

    @AppStorage("plt.nudges.dismissed") private var dismissedRaw: String = ""
    @Environment(ModuleStore.self) private var modules
    @State private var showAll: Bool = false
    /// Messages lus : retirés au retour sur l'Accueil, pas pendant l'ouverture (l'écran ouvert se refermerait).
    @State private var opened: [String] = []

    static let visibleCount: Int = 2
    /// Au-delà, les plus anciens identifiants masqués sont oubliés.
    static let memory: Int = 200

    var body: some View {
        FactsReader { facts in
            TimelineView(.periodic(from: Date(), by: 60)) { timeline in
                section(facts: facts, now: timeline.date)
            }
        }
    }

    private var dismissed: [String] {
        return dismissedRaw.split(separator: "\n").map { String($0) }
    }

    @ViewBuilder
    private func section(facts: AppFacts, now: Date) -> some View {
        let active: Set<String> = Set(ModuleRegistry.all.map { $0.id }.filter { modules.isActive($0) && !hiddenModules.contains($0) })
        let all: [ModuleNudge] = NudgeRanking.ranked(
            ModuleScreens.nudges(facts: facts, active: active, now: now, calendar: Calendar.current),
            dismissed: Set(dismissed))
        let shown: [ModuleNudge] = showAll ? all : Array(all.prefix(NudgesSection.visibleCount))
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: "À savoir",
                                 actionTitle: all.count > NudgesSection.visibleCount ? (showAll ? "Réduire" : "Tout voir (\(all.count))") : nil,
                                 action: { showAll.toggle() })
                PLTListGroup {
                    ForEach(shown) { nudge in
                        NavigationLink {
                            ModuleScreenHost(moduleID: nudge.moduleID)
                        } label: {
                            PLTRow(symbol: nudge.symbol, tone: nudge.tone, title: nudge.title, subtitle: nudge.message,
                                   showsChevron: true, showsSeparator: nudge.id != shown.last?.id)
                        }
                        .buttonStyle(.plain)
                        .simultaneousGesture(TapGesture().onEnded {
                            if nudge.isInformative { opened.append(nudge.id) }
                        })
                        .contextMenu {
                            Button {
                                dismiss(nudge.id)
                            } label: {
                                Label("Masquer", systemImage: "eye.slash")
                            }
                        }
                        .accessibilityAction(named: "Masquer") { dismiss(nudge.id) }
                    }
                }
            }
            .onAppear {
                if opened.isEmpty { return }
                for id in opened { dismiss(id) }
                opened = []
            }
        }
    }

    private func dismiss(_ id: String) {
        let next: [String] = Array((dismissed + [id]).suffix(NudgesSection.memory))
        dismissedRaw = next.joined(separator: "\n")
    }
}
