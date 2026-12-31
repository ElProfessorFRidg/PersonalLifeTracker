import SwiftUI

/// Petits objets en tête d'écran : ils montrent l'état écrit à côté et répondent au doigt. Muets pour VoiceOver, l'état est déjà dit en toutes lettres.

/// Un coup de doigt : l'objet balance puis se pose. Rien si les animations sont réduites.
struct ObjectSway: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let trigger: Int
    let angle: Double
    let anchor: UnitPoint

    func body(content: Content) -> some View {
        let size: Double = reducesMotion || reducesAnimations ? 0 : angle
        content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { (view, turn: Double) in
            view.rotationEffect(.degrees(turn * size), anchor: anchor)
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(1.0, duration: 0.12)
                CubicKeyframe(-0.7, duration: 0.18)
                CubicKeyframe(0.4, duration: 0.18)
                CubicKeyframe(-0.2, duration: 0.16)
                CubicKeyframe(0.0, duration: 0.16)
            }
        }
    }
}

// MARK: Cadenas

/// Le cadenas de l'app : ouvert, il se referme quand le verrouillage s'allume.
struct PadlockDrawing: View {
    let isLocked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Shackle()
                    .stroke(LinearGradient(colors: [Color(hex: 0xDDE2EA), Color(hex: 0x98A1B0)], startPoint: .top, endPoint: .bottom),
                            style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .frame(width: 60, height: 74)
                    .rotationEffect(.degrees(isLocked ? 0 : 26), anchor: .bottomTrailing)
                    .offset(y: isLocked ? -26 : -38)
                lockBody
            }
            .frame(width: 190, height: 160)
            .contentShape(Rectangle())
            .pltAnimation(.spring(duration: 0.45, bounce: 0.4), value: isLocked)
        }
        .buttonStyle(.pltTap)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .heavy), trigger: isLocked)
        .accessibilityHidden(true)
    }

    private var lockBody: some View {
        let hole: Color = Color(hex: 0x5C3D0C)
        return RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0xF6CB5F), Color(hex: 0xD9962A)], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .topLeading) {
                Capsule().fill(Color.white.opacity(0.4)).frame(width: 7, height: 34).padding(12)
            }
            .overlay {
                VStack(spacing: -6) {
                    Circle().fill(hole).frame(width: 20, height: 20)
                    Capsule().fill(hole).frame(width: 9, height: 26)
                }
            }
            .frame(width: 108, height: 86)
            .offset(y: 32)
    }
}

/// Un U à l'envers.
private struct Shackle: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        let radius: CGFloat = rect.width / 2
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addArc(center: CGPoint(x: rect.midX, y: rect.minY + radius), radius: radius, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return path
    }
}

// MARK: Pancarte de porte

/// « Libre », « Bientôt », « Occupé » : la pancarte accrochée à ta porte.
struct DoorHanger: View {
    enum Side: String {
        case free
        case soon
        case busy
    }

    let side: Side
    @State private var taps: Int = 0

    private var tint: Color {
        switch side {
        case .free: return Color(hex: 0x2C9E67)
        case .soon: return Color(hex: 0xC47A12)
        case .busy: return Color(hex: 0xCF4038)
        }
    }

    private var title: String {
        switch side {
        case .free: return "Libre"
        case .soon: return "Bientôt"
        case .busy: return "Occupé"
        }
    }

    private var symbol: String {
        switch side {
        case .free: return "sun.max.fill"
        case .soon: return "clock.fill"
        case .busy: return "moon.zzz.fill"
        }
    }

    var body: some View {
        Button { taps += 1 } label: {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(tint)
                    .overlay {
                        RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Color.white.opacity(0.35), lineWidth: 2).padding(6)
                    }
                    .overlay(alignment: .bottom) {
                        VStack(spacing: Theme.Spacing.s) {
                            Image(systemName: symbol).font(.system(size: 26, weight: .semibold))
                            Text(title).font(.system(size: 19, weight: .heavy, design: .rounded))
                        }
                        .foregroundStyle(Color.white)
                        .padding(.bottom, 22)
                    }
                    .frame(width: 104, height: 156)
                // La poignée passe dans le trou.
                Circle().fill(Color.black.opacity(0.28)).frame(width: 46, height: 46).offset(y: 14)
                Circle()
                    .fill(LinearGradient(colors: [Color(hex: 0xE4E8EE), Color(hex: 0x8E97A6)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 34, height: 34)
                    .offset(y: 16)
            }
            .modifier(ObjectSway(trigger: taps, angle: 14, anchor: UnitPoint(x: 0.5, y: 0.2)))
            .pltAnimation(.smooth(duration: 0.4), value: side)
            .frame(width: 190, height: 164)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .onChange(of: side) { taps += 1 }
        .accessibilityHidden(true)
    }
}

// MARK: Réveil qui dort

/// Aucun réveil à venir : il dort. Un doigt dessus, il sursaute et se rendort.
struct SleepingClock: View {
    @Environment(\.palette) private var palette
    @State private var taps: Int = 0
    @State private var isAwake: Bool = false
    private let shell: Color = Color(hex: 0xEE6A5C)
    private let ink: Color = Color(hex: 0x3A2A2A)

    var body: some View {
        Button { taps += 1 } label: {
            ZStack {
                ForEach([CGFloat(-1), CGFloat(1)], id: \.self) { (side: CGFloat) in
                    Capsule().fill(ink.opacity(0.75)).frame(width: 11, height: 30)
                        .rotationEffect(.degrees(Double(side) * -28))
                        .offset(x: side * 38, y: 66)
                    UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 4, bottomTrailingRadius: 4, topTrailingRadius: 22, style: .continuous)
                        .fill(Color(hex: 0xF4B23E))
                        .frame(width: 46, height: 26)
                        .rotationEffect(.degrees(Double(side) * 34))
                        .offset(x: side * 38, y: -48)
                }
                Circle().fill(shell).frame(width: 122, height: 122).offset(y: 10)
                Circle().fill(Color(hex: 0xFFF7E8)).frame(width: 96, height: 96).offset(y: 10)
                face.offset(y: 10)
                snore
            }
            .modifier(ObjectSway(trigger: taps, angle: 10, anchor: .bottom))
            .frame(width: 210, height: 176)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .medium), trigger: taps)
        .task(id: taps) {
            if taps == 0 { return }
            isAwake = true
            try? await Task.sleep(for: .seconds(1.3))
            if !Task.isCancelled { isAwake = false }
        }
        .accessibilityHidden(true)
    }

    private var face: some View {
        VStack(spacing: 10) {
            HStack(spacing: 22) {
                ForEach(0..<2, id: \.self) { (_: Int) in
                    ZStack {
                        SmileArc().stroke(ink, style: StrokeStyle(lineWidth: 4, lineCap: .round)).frame(width: 17, height: 7).opacity(isAwake ? 0 : 1)
                        Circle().fill(ink).frame(width: 12, height: 12).opacity(isAwake ? 1 : 0)
                    }
                    .frame(height: 14)
                }
            }
            Capsule().fill(ink).frame(width: isAwake ? 14 : 9, height: isAwake ? 14 : 5)
                .frame(height: 14)
        }
        .pltAnimation(.snappy(duration: 0.18), value: isAwake)
    }

    private var snore: some View {
        ForEach(0..<3, id: \.self) { (index: Int) in
            let step: CGFloat = CGFloat(index)
            Text("z")
                .font(.system(size: 16 + 5 * step, weight: .heavy, design: .rounded))
                .foregroundStyle(palette.heroOn.opacity(0.75 - 0.18 * Double(index)))
                .offset(x: 68 + 11 * step, y: -34 - 20 * step)
        }
        .opacity(isAwake ? 0 : 1)
        .pltAnimation(.smooth(duration: 0.3), value: isAwake)
    }
}

/// Un sourire, ou un œil fermé.
struct SmileArc: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.midX, y: rect.maxY + rect.height))
        return path
    }
}

// MARK: Soleil en vacances

/// Il met ses lunettes quand tout est en pause. Pause prévue : elles attendent sur le front.
struct HolidaySun: View {
    enum Glasses {
        case off
        case ready
        case on
    }

    let glasses: Glasses
    @State private var taps: Int = 0
    private let ink: Color = Color(hex: 0x4A2F06)

    private var drop: CGFloat {
        switch glasses {
        case .off: return -80
        case .ready: return -34
        case .on: return -6
        }
    }

    var body: some View {
        Button { taps += 1 } label: {
            ZStack {
                PLTGrow { (growth: Double) in
                    ZStack {
                        ForEach(0..<12, id: \.self) { (index: Int) in
                            Capsule().fill(Color(hex: 0xFFB92E))
                                .frame(width: 9, height: index.isMultiple(of: 2) ? 20 : 13)
                                .offset(y: -66)
                                .rotationEffect(.degrees(Double(index) * 30))
                        }
                    }
                    .rotationEffect(.degrees(-60 * (1 - growth)))
                    .scaleEffect(0.7 + 0.3 * growth)
                }
                Circle().fill(LinearGradient(colors: [Color(hex: 0xFFDF6B), Color(hex: 0xFFC02E)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 98, height: 98)
                VStack(spacing: 12) {
                    HStack(spacing: 26) {
                        Circle().fill(ink).frame(width: 9, height: 9)
                        Circle().fill(ink).frame(width: 9, height: 9)
                    }
                    SmileArc().stroke(ink, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                        .frame(width: glasses == .on ? 34 : 24, height: glasses == .on ? 11 : 7)
                }
                .offset(y: 6)
                shades
                    .offset(y: drop)
                    .opacity(glasses == .off ? 0 : 1)
            }
            .modifier(ObjectSway(trigger: taps, angle: 12, anchor: .center))
            .pltAnimation(.spring(duration: 0.55, bounce: 0.35), value: glasses)
            .frame(width: 190, height: 172)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .sensoryFeedback(.success, trigger: glasses) { (_: Glasses, new: Glasses) in new == .on }
        .accessibilityHidden(true)
    }

    private var shades: some View {
        HStack(spacing: 6) {
            lens
            lens
        }
        .overlay(alignment: .top) {
            Capsule().fill(Color(hex: 0x1B1E26)).frame(width: 92, height: 6)
        }
    }

    private var lens: some View {
        UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 14, bottomTrailingRadius: 14, topTrailingRadius: 5, style: .continuous)
            .fill(Color(hex: 0x1B1E26))
            .overlay(alignment: .topLeading) {
                Capsule().fill(Color.white.opacity(0.45)).frame(width: 5, height: 13).rotationEffect(.degrees(28)).padding(7)
            }
            .frame(width: 38, height: 27)
    }
}

// MARK: Bulle

/// La bulle de Demande-moi : elle cligne, penche la tête quand elle n'a pas compris.
struct AskBubble: View {
    let isPuzzled: Bool
    @State private var taps: Int = 0
    @State private var isBlinking: Bool = false
    private let ink: Color = Color(hex: 0x1E2A44)

    var body: some View {
        Button { taps += 1 } label: {
            ZStack {
                BubbleTail().fill(Color(hex: 0x4E84F0)).frame(width: 34, height: 30).offset(x: -34, y: 48)
                RoundedRectangle(cornerRadius: 38, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0x86B4FF), Color(hex: 0x4E84F0)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 146, height: 98)
                VStack(spacing: 9) {
                    HStack(spacing: 30) {
                        eye(height: isPuzzled ? 9 : 15)
                        eye(height: 15)
                    }
                    if isPuzzled {
                        Capsule().fill(ink).frame(width: 18, height: 5).rotationEffect(.degrees(-10))
                    } else {
                        SmileArc().stroke(ink, style: StrokeStyle(lineWidth: 5, lineCap: .round)).frame(width: 28, height: 8)
                    }
                }
                .offset(y: 2)
            }
            .rotationEffect(.degrees(isPuzzled ? -8 : 0))
            .modifier(ObjectSway(trigger: taps, angle: 7, anchor: .bottomLeading))
            .pltAnimation(.spring(duration: 0.45, bounce: 0.35), value: isPuzzled)
            .frame(width: 190, height: 136)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        // Deux clins d'œil à l'ouverture et à chaque doigt, puis elle attend : rien ne tourne en fond.
        .task(id: taps) {
            for pause in [0.9, 0.35] {
                try? await Task.sleep(for: .seconds(pause))
                if Task.isCancelled { return }
                isBlinking = true
                try? await Task.sleep(for: .seconds(0.13))
                isBlinking = false
            }
        }
        .accessibilityHidden(true)
    }

    private func eye(height: CGFloat) -> some View {
        return Capsule().fill(ink).frame(width: 11, height: isBlinking ? 3 : height)
            .frame(height: 16)
            .pltAnimation(.easeOut(duration: 0.1), value: isBlinking)
    }
}

private struct BubbleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX - rect.width * 0.25, y: rect.maxY), control: CGPoint(x: rect.midX, y: rect.maxY * 0.9))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY), control: CGPoint(x: rect.minX + rect.width * 0.12, y: rect.midY))
        path.closeSubpath()
        return path
    }
}
