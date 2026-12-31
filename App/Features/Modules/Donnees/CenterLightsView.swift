import SwiftUI

/// Cinq voyants reliés, allumés l'un après l'autre : ce qui marche, ce qui manque.
struct CenterLightsView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let lights: [CenterLight]
    @State private var isLit: Bool = false

    private var isStill: Bool { return reducesMotion || reducesAnimations }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(lights.enumerated()), id: \.element.name) { (index: Int, light: CenterLight) in
                lamp(light, order: index)
                    .frame(maxWidth: .infinity)
            }
        }
        .background(alignment: .top) {
            GeometryReader { (proxy: GeometryProxy) in
                let half: CGFloat = proxy.size.width / CGFloat(max(1, lights.count)) / 2
                Capsule().fill(palette.heroOn.opacity(0.18))
                    .frame(width: max(0, proxy.size.width - half * 2), height: 3)
                    .offset(x: half, y: 22)
            }
        }
        .onAppear { isLit = true }
    }

    private func lamp(_ light: CenterLight, order: Int) -> some View {
        let isOn: Bool = isStill || isLit
        return VStack(spacing: Theme.Spacing.xs) {
            ZStack {
                Circle().fill(palette.surface)
                Circle().fill(color(light.state)).opacity(isOn ? 1 : 0)
                Image(systemName: light.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(isOn && light.state != .off ? palette.background : palette.textSecondary)
            }
            .frame(width: 46, height: 46)
            .scaleEffect(isOn ? 1 : 0.8)
            .animation(isStill ? nil : .spring(duration: 0.4, bounce: 0.35).delay(Double(order) * 0.09), value: isLit)
            // En très grand texte, cinq noms ne tiennent pas : les voyants restent, la liste dessous explique.
            if !typeSize.isAccessibilitySize {
                Text(light.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.heroOn)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(light.name), \(light.state.spoken)")
    }

    private func color(_ state: CenterLight.State) -> Color {
        switch state {
        case .good: return palette.work
        case .watch: return palette.warning
        case .broken: return palette.danger
        case .off: return palette.fill
        }
    }
}
