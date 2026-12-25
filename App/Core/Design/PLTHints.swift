import SwiftUI

/// Réponses à toucher sous un champ : tes réponses d'avant, puis les plus courantes. Rien à proposer : rien à l'écran.
struct PLTHints: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pltReduceAnimations) private var reduceAnimations

    @Binding var text: String
    let known: [String]
    var common: [String] = []
    var title: (String) -> String = { $0 }
    /// Nil : le bouton remplit le champ, sans plus.
    var pick: ((String) -> Void)? = nil

    var body: some View {
        let items: [String] = FieldHints.list(typed: text, known: known, common: common)
        if !items.isEmpty {
            DOFlowLayout {
                ForEach(items, id: \.self) { (item: String) in
                    DOPill(title: title(item), isOn: FieldHints.isSame(item, text)) { choose(item) }
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion || reduceAnimations ? nil : .snappy(duration: 0.2), value: items)
            .sensoryFeedback(.selection, trigger: text) { (_: String, new: String) in items.contains(new) }
        }
    }

    private func choose(_ item: String) {
        if let pick = pick { pick(item) } else { text = item }
    }
}

/// Les tags déjà utilisés, sous le champ des tags.
struct PLTTagHints: View {
    @Binding var text: String
    let known: [String]

    var body: some View {
        let items: [String] = FieldHints.tags(typed: text, known: known)
        if !items.isEmpty {
            DOFlowLayout {
                ForEach(items, id: \.self) { (item: String) in
                    DOPill(title: item) { text = FieldHints.adding(item, to: text) }
                }
            }
        }
    }
}
