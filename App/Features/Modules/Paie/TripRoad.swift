import SwiftUI

/// La route de chez toi au taf. Le véhicule choisi la parcourt, à son allure.
struct TripRoad: View {
    @Environment(\.palette) private var palette
    let mode: ArgentTravelMode
    let km: Double
    let minutes: Int
    /// D'où part la route : chez toi, ou un autre lieu de taf.
    var start: String = "house.fill"

    private static let height: CGFloat = 96

    var body: some View {
        ZStack {
            TripRoadLine()
                .stroke(palette.separator, style: StrokeStyle(lineWidth: 14, lineCap: .round))
            TripRoadLine()
                .stroke(palette.textTertiary, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [7, 9]))
            ends
            TripVehicle(mode: mode)
                .id(mode)
            if let text = label {
                Text(text)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(palette.textSecondary)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .pltAnimation(.snappy, value: text)
            }
        }
        .frame(height: TripRoad.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(["Aller", mode.title.lowercased(), label].compactMap { $0 }.joined(separator: ", "))
    }

    private var label: String? {
        var parts: [String] = []
        if km > 0 { parts.append("\(String(format: "%g", locale: Locale(identifier: "fr_FR"), (km * 10).rounded() / 10))\u{00A0}km") }
        if minutes > 0 { parts.append(Formatting.duration(minutes: minutes)) }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private var ends: some View {
        HStack {
            place(start, color: palette.textSecondary)
            Spacer(minLength: 0)
            place("briefcase.fill", color: palette.work)
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }

    private func place(_ symbol: String, color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 44, height: 44)
            .background(palette.surfaceRaised, in: Circle())
            .overlay { Circle().strokeBorder(palette.edge, lineWidth: 1) }
    }
}

/// Le tracé, d'un bout à l'autre : une bosse douce.
struct TripRoadLine: Shape {
    static func point(_ share: Double, in size: CGSize) -> CGPoint {
        let inset: Double = 22
        let x: Double = inset + (Double(size.width) - inset * 2) * share
        let y: Double = Double(size.height) / 2 - 20 * sin(Double.pi * share)
        return CGPoint(x: x, y: y)
    }

    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.move(to: TripRoadLine.point(0, in: rect.size))
        for step in 1...40 { path.addLine(to: TripRoadLine.point(Double(step) / 40, in: rect.size)) }
        return path
    }
}

private struct TripVehicle: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @Environment(\.palette) private var palette
    let mode: ArgentTravelMode
    @State private var hasLeft: Bool = false

    var body: some View {
        let isStill: Bool = reducesMotion || reducesAnimations
        Image(systemName: symbol)
            .font(.system(size: 19, weight: .bold))
            .foregroundStyle(palette.accentOn)
            .frame(width: 38, height: 38)
            .background(palette.accent, in: Circle())
            // Il s'arrête en vue du taf, sans le cacher.
            .modifier(TripPosition(share: isStill || hasLeft ? 0.74 : 0.14))
            .animation(isStill ? nil : .easeInOut(duration: pace), value: hasLeft)
            .onAppear { hasLeft = true }
    }

    private var pace: Double {
        switch mode {
        case .car: return 0.9
        case .transit: return 1.1
        case .bike: return 1.5
        case .walk: return 2.4
        }
    }

    private var symbol: String {
        switch mode {
        case .car: return "car.fill"
        case .transit: return "tram.fill"
        case .bike: return "bicycle"
        case .walk: return "figure.walk"
        }
    }
}

private struct TripPosition: ViewModifier, Animatable {
    var share: Double

    var animatableData: Double {
        get { return share }
        set { share = newValue }
    }

    func body(content: Content) -> some View {
        GeometryReader { (proxy: GeometryProxy) in
            content.position(TripRoadLine.point(share, in: proxy.size))
        }
    }
}
