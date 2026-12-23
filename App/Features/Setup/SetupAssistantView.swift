import SwiftUI

/// Assistant de configuration. Poussé depuis Réglages ou depuis la carte de l'Accueil, sans argument.
/// Même lecture et mêmes écrans que l'Accueil (SetupReader).
struct SetupAssistantView: View {
    var body: some View {
        SetupReader { (setup: SetupSnapshot) in
            PLTHeroScreen(title: "Assistant de configuration", hero: {
                SetupAssistantHead(setup: setup)
            }, content: {
                SetupAssistantSection(title: "Ce qui reste", setup: setup, steps: setup.steps.filter { $0.status != .done })
                SetupAssistantSection(title: "C'est fait", setup: setup, steps: setup.steps.filter { $0.status == .done })
            })
        }
    }
}

private struct SetupAssistantHead: View {
    let setup: SetupSnapshot

    var body: some View {
        let isComplete: Bool = setup.next == nil
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            ReponseHero(label: "Ta configuration", value: isComplete ? "Prête" : "\(setup.progress.done) sur \(setup.progress.total)",
                        note: isComplete ? setup.completionMessage : nil)
            PLTSegmentBar(done: setup.progress.done, total: setup.progress.total)
                .accessibilityHidden(true)
            if !isComplete {
                Button { setup.performAll() } label: {
                    Label("Tout configurer", systemImage: "wand.and.stars")
                }
                .buttonStyle(PLTHeroButtonStyle(tone: .neutral, isPrimary: true))
            }
        }
    }
}

private struct SetupAssistantSection: View {
    let title: String
    let setup: SetupSnapshot
    let steps: [SetupStep]

    var body: some View {
        if !steps.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: title)
                PLTListGroup {
                    ForEach(steps, id: \.id) { (step: SetupStep) in
                        SetupStepRow(setup: setup, step: step, showsSeparator: step.id != steps.last?.id)
                    }
                }
            }
        }
    }
}
