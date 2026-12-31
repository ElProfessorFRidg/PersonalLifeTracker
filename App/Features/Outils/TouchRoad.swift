import SwiftUI

/// La route du trajet : ton véhicule la parcourt à l'ouverture, et la refait dans l'autre sens sous le doigt. Muette pour VoiceOver.
struct TouchRoad: View {
    let mode: TravelMode
    @State private var isThere: Bool = false
    @State private var taps: Int = 0

    var body: some View {
        Button {
            taps += 1
            isThere.toggle()
        } label: {
            GeometryReader { (space: GeometryProxy) in
                ZStack {
                    RoadLine().stroke(Color(hex: 0x2F3646), style: StrokeStyle(lineWidth: 30, lineCap: .round))
                    RoadLine().stroke(Color(hex: 0xC9CFDA), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [11, 11]))
                    stop(Color(hex: 0x5FE0A1)).position(RoadLine.point(0, in: space.size))
                    stop(Color(hex: 0xFFB92E)).position(RoadLine.point(1, in: space.size))
                    vehicle
                        // Demi-tour d'un coup : animé, il s'écraserait en route.
                        .scaleEffect(x: isThere || taps == 0 ? 1 : -1, y: 1)
                        .animation(nil, value: isThere)
                        .modifier(AlongRoad(progress: isThere ? 1 : 0, size: space.size))
                }
                .pltAnimation(.easeInOut(duration: 1.5), value: isThere)
            }
            .frame(height: 130)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .onAppear { if taps == 0 { isThere = true } }
        .accessibilityHidden(true)
    }

    private func stop(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 22, height: 22)
            .overlay { Circle().fill(Color(hex: 0x15171E)).frame(width: 9, height: 9) }
    }

    @ViewBuilder
    private var vehicle: some View {
        switch mode {
        case .transit: bus
        case .driving: car
        case .walking:
            Circle().fill(Color(hex: 0xFF6B5E)).frame(width: 42, height: 42)
                .overlay { Image(systemName: "figure.walk").font(.system(size: 22, weight: .bold)).foregroundStyle(.white) }
        }
    }

    private var bus: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9).fill(Color(hex: 0xFF6B5E)).frame(width: 54, height: 32)
            HStack(spacing: 4) {
                glass(11)
                glass(11)
                glass(15)
            }
            .offset(y: -5)
            wheels
        }
    }

    private var car: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0x4F8EF7)).frame(width: 32, height: 24).offset(x: -2, y: -9)
            RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x4F8EF7)).frame(width: 54, height: 18).offset(y: 4)
            HStack(spacing: 3) {
                glass(11)
                glass(11)
            }
            .offset(x: -2, y: -10)
            wheels
        }
    }

    private func glass(_ width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0xDFF1FF)).frame(width: width, height: 11)
    }

    private var wheels: some View {
        HStack(spacing: 16) {
            ForEach(0..<2, id: \.self) { (_: Int) in
                Circle().fill(Color(hex: 0x15171E)).frame(width: 12, height: 12)
                    .overlay { Circle().fill(Color(hex: 0xC9CFDA)).frame(width: 5, height: 5) }
            }
        }
        .offset(y: 15)
    }
}

/// Une bosse, dessinée et parcourue avec la même formule.
private struct RoadLine: Shape {
    static func point(_ share: CGFloat, in size: CGSize) -> CGPoint {
        let edge: CGFloat = 32
        let x: CGFloat = edge + share * max(0, size.width - 2 * edge)
        let wave: CGFloat = cos(share * 2 * .pi)
        return CGPoint(x: x, y: size.height * (0.62 + 0.18 * wave))
    }

    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.move(to: RoadLine.point(0, in: rect.size))
        for step in 1...40 { path.addLine(to: RoadLine.point(CGFloat(step) / 40, in: rect.size)) }
        return path
    }
}

private struct AlongRoad: ViewModifier, Animatable {
    var progress: CGFloat
    let size: CGSize

    var animatableData: CGFloat {
        get { return progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let here: CGPoint = RoadLine.point(progress, in: size)
        let before: CGPoint = RoadLine.point(max(0, progress - 0.02), in: size)
        let after: CGPoint = RoadLine.point(min(1, progress + 0.02), in: size)
        let slope: Double = Double(atan2(after.y - before.y, after.x - before.x))
        return content
            .rotationEffect(.radians(slope))
            .position(x: here.x, y: here.y - 14)
    }
}
