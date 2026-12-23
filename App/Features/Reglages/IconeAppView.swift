import SwiftUI

/// Choix de l'icône de l'app (section 49). Un toucher la change tout de suite.
struct IconeAppView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var current: AppIconChoice = AppIconSwitcher.current
    @State private var isChanging: Bool = false
    @State private var hasFailed: Bool = false

    var body: some View {
        PLTScreen(title: "Icône de l'app") {
            if hasFailed {
                PLTBanner(kind: .error, title: "L'icône n'a pas changé", message: "Réessaie dans un instant.")
            }
            LazyVGrid(columns: columns, spacing: Theme.Spacing.s) {
                ForEach(AppIconChoice.allCases) { (choice: AppIconChoice) in
                    tile(choice)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: current)
    }

    private var columns: [GridItem] {
        let width: CGFloat = typeSize.isAccessibilitySize ? 150 : 100
        return [GridItem(.adaptive(minimum: width), spacing: Theme.Spacing.s, alignment: .top)]
    }

    private func tile(_ choice: AppIconChoice) -> some View {
        let isSelected: Bool = choice == current
        let shape: RoundedRectangle = RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous)
        return Button {
            select(choice)
        } label: {
            VStack(spacing: Theme.Spacing.s) {
                AppIconThumbnail(name: choice.previewName, side: 72)
                HStack(spacing: Theme.Spacing.xs) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .accessibilityHidden(true)
                    }
                    Text(choice.title)
                        .multilineTextAlignment(.center)
                }
                .font(.footnote.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(palette.textPrimary)
            }
            .padding(.vertical, Theme.Spacing.m)
            .frame(maxWidth: .infinity)
            .background(isSelected ? palette.surface : Color.clear, in: shape)
            .overlay {
                if isSelected { shape.strokeBorder(palette.accent, lineWidth: 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func select(_ choice: AppIconChoice) {
        if choice == current || isChanging { return }
        let previous: AppIconChoice = current
        current = choice
        isChanging = true
        hasFailed = false
        Task { @MainActor in
            do {
                try await AppIconSwitcher.apply(choice)
            } catch {
                current = previous
                hasFailed = true
            }
            isChanging = false
        }
    }
}
