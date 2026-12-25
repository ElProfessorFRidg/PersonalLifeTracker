import SwiftUI

/// Sur un écran vide : ce que l'app connaît déjà, à toucher pour ouvrir le formulaire rempli.
struct PLTStarterList: View {
    let title: String
    let items: [Starter]
    let pick: (Starter) -> Void

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PLTSectionHeader(title: title)
                PLTListGroup {
                    ForEach(items) { (item: Starter) in
                        PLTRow(symbol: "plus", title: item.title, subtitle: item.detail, showsSeparator: item.id != items.last?.id,
                               action: { pick(item) })
                    }
                }
            }
        }
    }
}
