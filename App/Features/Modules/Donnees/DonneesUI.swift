import SwiftUI

/// Éléments d'écran partagés : pastilles qui passent à la ligne, flèches de période, ligne avec menu, bouton d'info.

/// Place les vues de gauche à droite et passe à la ligne quand il n'y a plus de place.
struct DOFlowLayout: Layout {
    var spacing: CGFloat = Theme.Spacing.s

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width: CGFloat = proposal.width ?? 320
        let frames: [CGRect] = frames(subviews, width: width)
        let height: CGFloat = frames.map { $0.maxY }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames: [CGRect] = frames(subviews, width: bounds.width)
        for index in subviews.indices {
            let frame: CGRect = frames[index]
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                                  anchor: .topLeading,
                                  proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func frames(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var result: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for view in subviews {
            let size: CGSize = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            let w: CGFloat = min(size.width, width)
            if x > 0 && x + w > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            result.append(CGRect(x: x, y: y, width: w, height: size.height))
            x += w + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return result
    }
}

/// Pastille à toucher, 44 pt de haut. La coche double la couleur quand elle est choisie.
struct DOPill: View {
    @Environment(\.palette) private var palette
    let title: String
    var isOn: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.xs) {
                if isOn {
                    Image(systemName: "checkmark").font(.caption.weight(.bold)).accessibilityHidden(true)
                }
                Text(title).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
            }
            .foregroundStyle(isOn ? palette.accentOn : palette.accent)
            .padding(.horizontal, Theme.Spacing.m)
            .frame(minHeight: 44)
            .background(isOn ? palette.accent : palette.accentSoft, in: Capsule())
        }
        .buttonStyle(.pltTap)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}

/// Suggestions groupées qui passent à la ligne.
struct DOSuggestions: View {
    let items: [String]
    let action: (String) -> Void

    var body: some View {
        DOFlowLayout {
            ForEach(items, id: \.self) { item in
                DOPill(title: DonneesText.kept(item)) { action(item) }
            }
        }
    }
}

/// Période au centre, flèches rondes autour, comme l'écran Planning.
struct DOPeriodNav: View {
    @Environment(\.palette) private var palette
    let title: String
    let previousLabel: String
    let nextLabel: String
    var canGoBack: Bool = true
    var canGoForward: Bool = true
    let move: (Int) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            PLTIconButton(systemName: "chevron.left", label: previousLabel) { move(-1) }
                .disabled(!canGoBack)
                .opacity(canGoBack ? 1 : 0.4)
            Text(title)
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .contentTransition(.numericText())
                .pltAnimation(.snappy(duration: 0.3), value: title)
                .accessibilityAddTraits(.isHeader)
            PLTIconButton(systemName: "chevron.right", label: nextLabel) { move(1) }
                .disabled(!canGoForward)
                .opacity(canGoForward ? 1 : 0.4)
        }
        .pltPeriodSwipe(canGoBack: canGoBack, canGoForward: canGoForward, move: move)
    }
}

/// Ligne de liste dont les actions sont dans un menu à droite. À placer dans un PLTListGroup.
struct DOMenuRow<Actions: View>: View {
    @Environment(\.palette) private var palette
    private let title: String
    private let subtitle: String?
    private let value: String?
    private let actions: Actions

    init(title: String, subtitle: String? = nil, value: String? = nil, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.subtitle = subtitle.map { DonneesText.kept(DonneesText.label($0)) }
        self.value = value
        self.actions = actions()
    }

    var body: some View {
        Menu {
            actions
        } label: {
            row
        }
        .buttonStyle(.pltTap)
        .accessibilityHint("Actions")
    }

    private var row: some View {
        HStack(spacing: Theme.Spacing.s) {
            texts
            Spacer(minLength: Theme.Spacing.s)
            if let value = value {
                Text(value).font(.body.monospacedDigit()).foregroundStyle(palette.textPrimary)
            }
            Image(systemName: "ellipsis.circle")
                .font(.body)
                .foregroundStyle(palette.accent)
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
        }
        .padding(.leading, Theme.Spacing.m)
        .padding(.trailing, Theme.Spacing.xs)
        .padding(.vertical, Theme.Spacing.s)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .overlay(alignment: .bottom) { DODivider() }
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(title).font(.body).foregroundStyle(palette.textPrimary)
            if let subtitle = subtitle {
                Text(subtitle).font(.subheadline).foregroundStyle(palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct DODivider: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Rectangle()
            .fill(palette.separator)
            .frame(height: 0.5)
            .padding(.leading, Theme.Spacing.m)
    }
}

/// « i » qui ouvre le détail long : l'écran reste court, l'information n'est pas perdue.
struct DOInfoButton: View {
    @Environment(\.palette) private var palette
    @State private var isShown: Bool = false
    let title: String
    let message: String

    var body: some View {
        Button {
            isShown = true
        } label: {
            Image(systemName: "info.circle")
                .font(.body)
                .foregroundStyle(palette.accent)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .accessibilityLabel("Infos : \(title)")
        .alert(title, isPresented: $isShown) {
            Button("Fermer", role: .cancel) { }
        } message: {
            Text(message)
        }
    }
}

/// Mention courte (« Estimation », « À vérifier ») avec, si besoin, le détail derrière un « i ».
struct DOMention: View {
    @Environment(\.palette) private var palette
    let text: String
    var detail: String? = nil

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(DonneesText.kept(DonneesText.label(text)))
                .font(.footnote)
                .foregroundStyle(palette.textSecondary)
            if let detail = detail {
                DOInfoButton(title: text, message: detail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Bouton principal qui ouvre un formulaire replié quand l'écran a déjà du contenu.
struct DOAddButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "plus")
        }
        .buttonStyle(.pltPrimary)
    }
}
