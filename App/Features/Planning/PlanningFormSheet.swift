import SwiftUI

/// Feuille de saisie du Planning, du calendrier et des congés : contenu en cartes, action principale sous le pouce.
struct PlanningFormSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    private let title: String
    private let actionTitle: String
    private let isEnabled: Bool
    private let action: () -> Void
    private let content: Content

    init(title: String, actionTitle: String = "Enregistrer", isEnabled: Bool = true, action: @escaping () -> Void,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.actionTitle = actionTitle
        self.isEnabled = isEnabled
        self.action = action
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            PLTScreen(title: title) { content }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    PLTActionBar {
                        Button(actionTitle, action: action)
                            .buttonStyle(.pltPrimary)
                            .disabled(!isEnabled)
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fermer") { dismiss() }
                    }
                }
        }
    }
}
