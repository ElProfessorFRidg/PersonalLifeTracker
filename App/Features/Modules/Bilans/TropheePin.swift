import SwiftUI

extension TropheeKind {
    /// La couleur de l'émail.
    var enamel: UInt32 {
        switch self {
        case .hours: return 0x0B6B45
        case .days: return 0x1D4F91
        case .onTime: return 0xBF3A2B
        case .contract: return 0x0E7770
        case .evenings: return 0x26285C
        case .mornings: return 0xD97712
        case .sundays: return 0x86492A
        case .holidays: return 0x7B1E3A
        case .rest: return 0x3C6A80
        case .weekends: return 0x12879B
        case .study: return 0x9E2A6D
        case .both: return 0xC4476C
        case .weeks: return 0x55701B
        }
    }

    /// Distance du bord au centre dans une direction : chaque pin's a sa découpe.
    private func reach(_ angle: Double) -> Double {
        func petals(_ count: Double, _ depth: Double, from start: Double = 0) -> Double { return 1 - depth + depth * cos(count * (angle - start)) }
        func square(_ power: Double, from start: Double = 0) -> Double {
            let x: Double = abs(cos(angle - start))
            let y: Double = abs(sin(angle - start))
            return pow(pow(x, power) + pow(y, power), -1 / power)
        }
        func sides(_ count: Double, _ round: Double, from start: Double) -> Double {
            let step: Double = 2 * Double.pi / count
            let turn: Double = (angle - start + 4 * Double.pi).truncatingRemainder(dividingBy: step) - step / 2
            return cos(step / 2) / cos(turn) * (1 - round) + round * 0.93
        }
        switch self {
        case .hours: return 1
        case .days: return square(4.5)
        case .onTime: return petals(24, 0.022)
        case .contract: return petals(10, 0.05)
        case .evenings: return sides(6, 0.35, from: Double.pi / 6)
        case .mornings: return petals(16, 0.06)
        case .sundays: return petals(6, 0.07)
        case .holidays: return sides(8, 0.2, from: Double.pi / 8)
        case .rest: return square(3)
        case .weekends: return petals(8, 0.06)
        case .study: return sides(5, 0.4, from: -Double.pi / 2)
        case .both: return petals(4, 0.09, from: Double.pi / 4)
        case .weeks: return square(2.6, from: Double.pi / 4)
        }
    }

    fileprivate static let outlines: [TropheeKind: [CGPoint]] = Dictionary(uniqueKeysWithValues: allCases.map { (kind: TropheeKind) -> (TropheeKind, [CGPoint]) in
        let angles: [Double] = (0..<180).map { Double($0) / 180 * 2 * Double.pi }
        let far: Double = max(1, angles.map { kind.reach($0) }.max() ?? 1)
        return (kind, angles.map { (a: Double) -> CGPoint in
            let r: Double = kind.reach(a) / far
            return CGPoint(x: r * cos(a), y: r * sin(a))
        })
    })
}

private struct TropheeForme: Shape {
    let kind: TropheeKind

    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        let r: CGFloat = min(rect.width, rect.height) / 2
        path.addLines((TropheeKind.outlines[kind] ?? []).map { CGPoint(x: rect.midX + $0.x * r, y: rect.midY + $0.y * r) })
        path.closeSubpath()
        return path
    }
}

/// Le métal d'un palier : éclat, corps, ombre.
private struct TropheeMetal {
    let shine: Color
    let body: Color
    let shade: Color

    init(level: Int) {
        let tints: [(UInt32, UInt32, UInt32)] = [(0xF2C094, 0xB06E40, 0x6B3A1B), (0xFFFFFF, 0xB9C2CD, 0x6E7887), (0xFFF0B0, 0xE3AF31, 0x8F610A),
                                                 (0xFFFFFF, 0xCFE0E6, 0x7F97A2), (0xB9D6FF, 0x3472E6, 0x123A8C), (0xFFB3BC, 0xDC2B45, 0x7A0D21),
                                                 (0xFFFFFF, 0xF6C9E6, 0x8FB9E8)]
        let t: (UInt32, UInt32, UInt32) = tints[max(0, min(level, tints.count) - 1)]
        shine = Color(hex: t.0)
        body = Color(hex: t.1)
        shade = Color(hex: t.2)
    }

    /// L'éclat glisse quand le pin's penche.
    func sheen(_ lean: Double) -> LinearGradient {
        let s: Double = max(-0.4, min(0.4, lean))
        return LinearGradient(stops: [.init(color: shine, location: 0), .init(color: body, location: 0.3), .init(color: shine, location: 0.5),
                                      .init(color: body, location: 0.7), .init(color: shade, location: 1)],
                              startPoint: UnitPoint(x: 0.15 + s, y: 0), endPoint: UnitPoint(x: 0.85 + s, y: 1))
    }
}

/// Un pin's émaillé, bordé du métal de son palier. Palier 0 : son empreinte vide.
struct TropheePin: View {
    @Environment(\.palette) private var palette
    let kind: TropheeKind
    let level: Int
    var size: CGFloat = 84
    /// De -1 à 1 : de quel côté il penche.
    var lean: Double = 0
    /// Au dos, la date gravée.
    var engraved: [String]? = nil

    var body: some View {
        ZStack {
            if level == 0 {
                hollow
            } else {
                metal
                if engraved == nil { face } else { back }
            }
        }
        .frame(width: size, height: size)
    }

    private var tint: TropheeMetal { return TropheeMetal(level: level) }

    private var hollow: some View {
        TropheeForme(kind: kind)
            .fill(palette.fill)
            .overlay { TropheeForme(kind: kind).stroke(palette.separator, lineWidth: 1.5) }
            .overlay { symbol.foregroundStyle(palette.textSecondary.opacity(0.55)) }
    }

    private var metal: some View {
        TropheeForme(kind: kind)
            .fill(tint.sheen(lean))
            .background { TropheeForme(kind: kind).fill(tint.shade).offset(y: size * 0.018) }
            .shadow(color: .black.opacity(0.35), radius: size * 0.04, y: size * 0.035)
            .overlay {
                if level >= 4 {
                    TropheeForme(kind: kind).stroke(tint.shade.opacity(0.75), lineWidth: max(1, size * 0.013)).padding(size * 0.05)
                }
            }
    }

    private var rim: CGFloat { return size * (level >= 4 ? 0.105 : 0.066) }

    private var face: some View {
        let color: Color = Color(hex: kind.enamel)
        return ZStack {
            TropheeForme(kind: kind).fill(tint.shade).padding(rim - size * 0.011)
            TropheeForme(kind: kind)
                .fill(color)
                .overlay { LinearGradient(colors: [.white.opacity(0.18), .clear, .black.opacity(0.14)], startPoint: .top, endPoint: .bottom) }
                .overlay {
                    Ellipse().fill(.white.opacity(0.16)).frame(width: size * 0.95, height: size * 0.55)
                        .rotationEffect(.degrees(-14)).offset(x: size * (-0.1 + 0.25 * lean), y: size * -0.37)
                }
                .clipShape(TropheeForme(kind: kind))
                .padding(rim)
            symbol.foregroundStyle(.black.opacity(0.28)).offset(y: size * 0.012)
            symbol.foregroundStyle(Color(hex: 0xFFF6E3))
        }
    }

    private var symbol: some View {
        Image(systemName: kind.symbol)
            .resizable()
            .scaledToFit()
            .fontWeight(.semibold)
            .frame(width: size * 0.38, height: size * 0.34)
    }

    private var back: some View {
        VStack(spacing: 0) {
            ForEach(Array((engraved ?? []).enumerated()), id: \.offset) { (index: Int, line: String) in
                Text(line)
                    .font(.system(size: size * (index == 0 ? 0.13 : 0.1), weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
        .frame(width: size * 0.7)
        .foregroundStyle(tint.shade)
        .shadow(color: tint.shine.opacity(0.9), radius: 0, x: 0, y: size * 0.005)
    }
}

/// Le grand pin's qu'on manipule : il penche sous le doigt, et se retourne d'un toucher ou d'un coup de pouce.
struct TropheeTurnable: View {
    let trophee: Trophee
    let engraved: [String]
    let size: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    @State private var turn: Double = 0
    @State private var lean: CGSize = .zero
    @State private var flips: Int = 0

    private var isStill: Bool { return reducesMotion || reducesAnimations }

    var body: some View {
        TropheeSpin(turn: turn + Double(lean.width) * 0.45, tip: Double(-lean.height) * 0.3, trophee: trophee, engraved: engraved, size: size)
            .contentShape(Rectangle())
            .onTapGesture { flip(1) }
            .highPriorityGesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { (value: DragGesture.Value) in
                        if !isStill { lean = CGSize(width: limited(value.translation.width), height: limited(value.translation.height)) }
                    }
                    .onEnded { (value: DragGesture.Value) in
                        let far: CGFloat = value.predictedEndTranslation.width
                        if abs(far) > size * 0.7 { flip(far > 0 ? 1 : -1) }
                        withAnimation(isStill ? nil : .spring(duration: 0.6, bounce: 0.4)) { lean = .zero }
                    }
            )
            .sensoryFeedback(.impact(weight: .medium), trigger: flips)
            .accessibilityElement()
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel(["Pin's \(trophee.metal ?? "à gagner")", trophee.headline, trophee.dates.isEmpty ? "" : engraved.joined(separator: " ")]
                .filter { !$0.isEmpty }.joined(separator: ", "))
    }

    /// Il résiste au bord, comme un ressort.
    private func limited(_ value: CGFloat) -> CGFloat {
        let most: CGFloat = 90
        return most * value / (most + abs(value)) * 1.6
    }

    private func flip(_ way: Double) {
        guard trophee.isUnlocked else { return }
        flips += 1
        withAnimation(isStill ? nil : .spring(duration: 0.75, bounce: 0.25)) { turn += 180 * way }
    }
}

/// Change de face au bon moment : quand le pin's passe par la tranche.
private struct TropheeSpin: View, Animatable {
    var turn: Double
    var tip: Double
    let trophee: Trophee
    let engraved: [String]
    let size: CGFloat

    var animatableData: AnimatablePair<Double, Double> {
        get { return AnimatablePair(turn, tip) }
        set {
            turn = newValue.first
            tip = newValue.second
        }
    }

    var body: some View {
        let angle: Double = turn * Double.pi / 180
        let isBack: Bool = cos(angle) < 0
        TropheePin(kind: trophee.kind, level: trophee.level, size: size, lean: sin(angle) * 0.9 * (isBack ? -1 : 1), engraved: isBack ? engraved : nil)
            .scaleEffect(x: isBack ? -1 : 1)
            .rotation3DEffect(.degrees(turn), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .rotation3DEffect(.degrees(tip), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
    }
}

/// Un pin's qui tourne sur lui-même, puis se repose.
struct TropheeSpinning: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let kind: TropheeKind
    let level: Int
    let size: CGFloat

    private static let loop: Double = 3.4

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reducesMotion || reducesAnimations)) { timeline in
            let time: Double = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: TropheeSpinning.loop) / TropheeSpinning.loop
            let part: Double = min(1, time / 0.55)
            let eased: Double = part * part * (3 - 2 * part)
            TropheeSpin(turn: reducesMotion || reducesAnimations ? 0 : eased * 360, tip: 0,
                        trophee: Trophee(kind: kind, count: kind.levels[level - 1], dates: Array(repeating: Date.distantPast, count: level)),
                        engraved: [], size: size)
        }
    }
}
