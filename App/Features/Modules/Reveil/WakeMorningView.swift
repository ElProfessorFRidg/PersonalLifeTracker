import SwiftUI

/// La nuit finit où tu poses le réveil. Glisse-le : l'heure suit.
struct WakeMorningView: View {
    let prep: Int
    let travel: Int
    let traveller: String
    let destination: String
    /// Pendant le geste, puis nil au lever du doigt.
    let onMove: (Int?) -> Void

    @State private var held: (axis: WakeAxis, prep: Int)? = nil

    private static let height: CGFloat = 104
    private static let night: Color = Color(hex: 0x1C2456)
    private static let ink: Color = Color(hex: 0x2A1C10)
    private static let stars: [(x: Double, y: Double, size: CGFloat)] = [
        (0.07, 0.62, 2.5), (0.13, 0.18, 2), (0.21, 0.44, 3), (0.27, 0.76, 2), (0.33, 0.22, 2.5), (0.40, 0.56, 2), (0.47, 0.30, 3), (0.54, 0.70, 2), (0.60, 0.16, 2), (0.68, 0.50, 2.5)
    ]

    var body: some View {
        let axis: WakeAxis = held?.axis ?? WakeAxis(prep: prep, travel: travel)
        GeometryReader { (proxy: GeometryProxy) in
            let width: CGFloat = proxy.size.width
            let wake: CGFloat = width * axis.position(minutesBefore: prep + travel)
            let leave: CGFloat = width * axis.position(minutesBefore: travel)
            ZStack(alignment: .topLeading) {
                WakeMorningView.night
                ForEach(0..<WakeMorningView.stars.count, id: \.self) { (index: Int) in
                    let star: (x: Double, y: Double, size: CGFloat) = WakeMorningView.stars[index]
                    Circle().fill(.white)
                        .frame(width: star.size, height: star.size)
                        .position(x: width * star.x, y: proxy.size.height * star.y)
                        .opacity(width * star.x < wake - 20 ? 0.8 : 0)
                }
                LinearGradient(colors: [Color(hex: 0xFF9A6B), Color(hex: 0xFFD08A), Color(hex: 0xCDE8F5)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: max(0, width - wake))
                    .offset(x: wake)
                road(from: leave, width: width)
                knob.position(x: wake, y: proxy.size.height / 2)
            }
            .pltAnimation(.smooth(duration: 0.3), value: wake)
            .pltDrag { (distance: CGFloat, velocity: CGFloat?) in
                let start: (axis: WakeAxis, prep: Int) = held ?? (axis: axis, prep: prep)
                if held == nil { held = start }
                onMove(start.axis.prep(from: start.prep, travel: travel, distance: Double(distance), width: Double(width)))
                if velocity != nil {
                    held = nil
                    onMove(nil)
                }
            }
        }
        .frame(height: WakeMorningView.height)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group, style: .continuous))
        .sensoryFeedback(.selection, trigger: prep)
        .onDisappear { if held != nil { onMove(nil) } }
        // Les mêmes minutes se règlent plus bas, avec leurs mots.
        .accessibilityHidden(true)
    }

    private var knob: some View {
        Image(systemName: "alarm.fill")
            .font(.system(size: 21, weight: .bold))
            .foregroundStyle(WakeMorningView.ink)
            .frame(width: 50, height: 50)
            .background(.white, in: Circle())
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
            .overlay {
                Capsule().fill(.white).frame(width: 3, height: 24).offset(y: -39)
                Capsule().fill(.white).frame(width: 3, height: 24).offset(y: 39)
            }
    }

    /// Du départ jusqu'au bord : la route, et où elle mène.
    private func road(from leave: CGFloat, width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Path { (p: inout Path) in
                p.move(to: CGPoint(x: leave, y: 88))
                p.addLine(to: CGPoint(x: width, y: 88))
            }
            .stroke(WakeMorningView.ink.opacity(0.75), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [7, 7]))
            if width - leave > 34 {
                Image(systemName: traveller)
                    .font(.system(size: 17, weight: .bold))
                    .position(x: leave + 13, y: 70)
            }
            if width - leave > 70 {
                Image(systemName: destination)
                    .font(.system(size: 17, weight: .bold))
                    .position(x: width - 18, y: 70)
            }
        }
        .foregroundStyle(WakeMorningView.ink)
    }
}
