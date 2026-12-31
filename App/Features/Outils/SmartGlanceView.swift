import SwiftUI

/// Le petit dessin d'une carte « Pour toi » : jauge, page de calendrier, cadran ou barres. La raison écrite dessous le dit aussi.
struct SmartGlanceView: View {
    @Environment(\.palette) private var palette
    let glance: SmartGlance
    let ink: Color

    var body: some View {
        PLTGrow { (growth: Double) in
            switch glance {
            case .share(let part): share(part * growth)
            case .day(let date): leaf(date, growth: growth)
            case .time(let date): SmartClockFace(hours: hours(date), growth: growth, ink: ink, dial: palette.surfaceRaised)
            case .bars(let values): bars(values, growth: growth)
            }
        }
        .frame(width: 52, height: 52)
    }

    private func share(_ part: Double) -> some View {
        ZStack {
            Circle().stroke(palette.surfaceRaised, lineWidth: 8)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, part)))
                .stroke(ink, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(4)
    }

    /// La page tombe en place, le mois en haut et le jour dessous.
    private func leaf(_ date: Date, growth: Double) -> some View {
        VStack(spacing: 0) {
            Text(date.formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: "fr_FR"))).replacingOccurrences(of: ".", with: "").uppercased())
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(palette.background)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .frame(height: 16)
                .background(ink)
            Text(date.formatted(.dateTime.day(.defaultDigits)))
                .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.surfaceRaised)
        }
        .frame(width: 46, height: 50)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .rotation3DEffect(.degrees((1 - growth) * -70), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.5)
        .opacity(growth)
    }

    private func bars(_ values: [Double], growth: Double) -> some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(values.enumerated()), id: \.offset) { (index: Int, value: Double) in
                Capsule()
                    .fill(index == values.count - 1 ? ink : ink.opacity(0.55))
                    .frame(maxWidth: 6)
                    .frame(height: max(5, 46 * value * growth))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private func hours(_ date: Date) -> Double {
        let parts: DateComponents = Calendar.current.dateComponents([.hour, .minute], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    }
}

/// Les aiguilles partent de midi et tournent jusqu'à l'heure dite.
private struct SmartClockFace: View, Animatable {
    let hours: Double
    var growth: Double
    let ink: Color
    let dial: Color

    var animatableData: Double {
        get { return growth }
        set { growth = newValue }
    }

    var body: some View {
        Canvas { (context: inout GraphicsContext, size: CGSize) in
            let middle: CGPoint = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius: CGFloat = min(size.width, size.height) / 2 - 1
            context.fill(Path(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2)), with: .color(dial))
            func point(_ turn: Double, _ length: CGFloat) -> CGPoint {
                let angle: Double = turn * 2 * .pi - .pi / 2
                return CGPoint(x: middle.x + length * CGFloat(cos(angle)), y: middle.y + length * CGFloat(sin(angle)))
            }
            for tick in 0..<12 {
                let line: Path = Path { (path: inout Path) in
                    path.move(to: point(Double(tick) / 12, radius - 3))
                    path.addLine(to: point(Double(tick) / 12, radius - (tick % 3 == 0 ? 7 : 5)))
                }
                context.stroke(line, with: .color(ink.opacity(tick % 3 == 0 ? 0.8 : 0.35)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
            let now: Double = hours.truncatingRemainder(dividingBy: 12) * growth
            for (turn, length, width) in [(now / 12, radius * 0.45, CGFloat(4)), (now, radius * 0.68, CGFloat(2.5))] {
                let hand: Path = Path { (path: inout Path) in
                    path.move(to: middle)
                    path.addLine(to: point(turn, length))
                }
                context.stroke(hand, with: .color(ink), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            context.fill(Path(ellipseIn: CGRect(x: middle.x - 2.5, y: middle.y - 2.5, width: 5, height: 5)), with: .color(ink))
        }
    }
}
