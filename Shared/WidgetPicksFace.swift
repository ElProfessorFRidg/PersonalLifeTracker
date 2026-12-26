import SwiftUI

/// Les propositions dessinées dans un widget. Ici et pas dans l'extension : l'écran « Widgets » montre le même dessin en aperçu.
struct WidgetPicksFace: View {
    enum Size { case small, medium }

    let picks: [WidgetPick]
    /// Dite quand il n'y a rien à proposer : le prochain créneau.
    let quiet: String
    let size: Size

    private var palette: Palette { return Theme.dark }

    var body: some View {
        if let first = picks.first {
            if size == .small { one(first) } else { list }
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                title
                Spacer(minLength: 0)
                Text(quiet)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var title: some View {
        Text("Pour toi").font(.caption.weight(.semibold)).foregroundStyle(palette.textSecondary)
    }

    private func one(_ pick: WidgetPick) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            icon(pick, side: 36)
            Spacer(minLength: Theme.Spacing.xs)
            Text(pick.title)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            if !pick.reason.isEmpty {
                Text(pick.reason)
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .privacySensitive()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    /// Trois lignes si la place le permet, sinon deux : jamais une ligne coupée.
    private var list: some View {
        ViewThatFits(in: .vertical) {
            rows(3)
            rows(2)
            rows(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func rows(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            ForEach(picks.prefix(count)) { (pick: WidgetPick) in
                if let url = WidgetLink.url(for: pick.moduleID) {
                    Link(destination: url) { row(pick) }
                }
            }
        }
    }

    private func row(_ pick: WidgetPick) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            icon(pick, side: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(pick.title)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                if !pick.reason.isEmpty {
                    Text(pick.reason)
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .privacySensitive()
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func icon(_ pick: WidgetPick, side: CGFloat) -> some View {
        Image(systemName: pick.symbol)
            .font(.system(size: side * 0.45, weight: .semibold))
            .foregroundStyle(pick.tone == .neutral ? palette.textPrimary : pick.tone.color(palette))
            .frame(width: side, height: side)
            .background(palette.surfaceRaised, in: Circle())
            .accessibilityHidden(true)
    }
}
