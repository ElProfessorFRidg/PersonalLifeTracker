import SwiftUI

/// La suite des petits objets : tirelire, nuage, portefeuille, équipe, échange. Muets pour VoiceOver, eux aussi.

// MARK: Tirelire

/// Une pièce y tombe quand l'argent mis de côté monte, ou quand on la touche.
struct PiggyBank: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    let savedCents: Int
    @State private var coins: Int = 0
    private let skin: Color = Color(hex: 0xF59BB4)
    private let shade: Color = Color(hex: 0xDC7793)
    private let ink: Color = Color(hex: 0x5A2536)

    var body: some View {
        Button { coins += 1 } label: {
            ZStack {
                coin
                pig.modifier(ObjectSway(trigger: coins, angle: 5, anchor: .bottom))
            }
            .frame(width: 210, height: 170)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .medium), trigger: coins)
        .onChange(of: savedCents) { (old: Int, new: Int) in if new > old { coins += 1 } }
        .accessibilityHidden(true)
    }

    private var pig: some View {
        ZStack {
            // La queue.
            Circle().trim(from: 0.1, to: 0.85).stroke(shade, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .frame(width: 18, height: 18).offset(x: -80, y: 6)
            ForEach([CGFloat(-38), CGFloat(34)], id: \.self) { (x: CGFloat) in
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(shade).frame(width: 22, height: 30).offset(x: x, y: 60)
            }
            Ellipse().fill(LinearGradient(colors: [skin, shade], startPoint: UnitPoint(x: 0.5, y: 0.35), endPoint: UnitPoint(x: 0.5, y: 1.25)))
                .frame(width: 148, height: 108).offset(y: 14)
            // L'oreille.
            UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 16, bottomTrailingRadius: 16, topTrailingRadius: 16, style: .continuous)
                .fill(shade).frame(width: 28, height: 28).rotationEffect(.degrees(18)).offset(x: 34, y: -28)
            Circle().fill(ink).frame(width: 9, height: 9).offset(x: 44, y: 2)
            Capsule().fill(shade).frame(width: 26, height: 34)
                .overlay {
                    VStack(spacing: 7) {
                        Circle().fill(ink).frame(width: 5, height: 5)
                        Circle().fill(ink).frame(width: 5, height: 5)
                    }
                }
                .offset(x: 72, y: 16)
            // La fente.
            Capsule().fill(ink.opacity(0.75)).frame(width: 34, height: 6).offset(x: -8, y: -35)
        }
    }

    private var coin: some View {
        let depth: CGFloat = reducesMotion || reducesAnimations ? 0 : 52
        return Circle().fill(Color(hex: 0xF6B93B))
            .overlay { Circle().strokeBorder(Color(hex: 0xFFE08A), lineWidth: 3) }
            .overlay { Text("€").font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(Color(hex: 0x8A5A0B)) }
            .frame(width: 30, height: 30)
            .keyframeAnimator(initialValue: CGFloat(0), trigger: coins) { (view, fall: CGFloat) in
                view.offset(x: -8, y: -68 + depth * fall)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(1.0, duration: 0.35)
                    LinearKeyframe(1.0, duration: 0.25)
                    MoveKeyframe(-0.3)
                    SpringKeyframe(0.0, duration: 0.35, spring: Spring(duration: 0.35, bounce: 0.3))
                }
            }
    }
}

// MARK: Nuage

/// Il pleut tant que la journée pèse. Une fois dite, le soleil revient derrière.
struct RoughCloud: View {
    let isTold: Bool
    @State private var taps: Int = 0

    private var tint: Color { return isTold ? Color(hex: 0xEDF1F7) : Color(hex: 0x9AA6BA) }

    var body: some View {
        Button { taps += 1 } label: {
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(hex: 0xFFDF6B), Color(hex: 0xFFB92E)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 72, height: 72)
                    .offset(x: 42, y: isTold ? -38 : 0)
                    .opacity(isTold ? 1 : 0)
                ForEach(0..<4, id: \.self) { (index: Int) in
                    Capsule().fill(Color(hex: 0x5AA9F0))
                        .frame(width: 6, height: 20)
                        .rotationEffect(.degrees(14))
                        .offset(x: -42 + 28 * CGFloat(index), y: index.isMultiple(of: 2) ? 52 : 62)
                }
                .opacity(isTold ? 0 : 1)
                cloud.modifier(ObjectSway(trigger: taps, angle: 5, anchor: .center))
            }
            .pltAnimation(.spring(duration: 0.7, bounce: 0.25), value: isTold)
            .frame(width: 210, height: 160)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityHidden(true)
    }

    private var cloud: some View {
        ZStack {
            Capsule().fill(tint).frame(width: 142, height: 54).offset(y: 12)
            Circle().fill(tint).frame(width: 74, height: 74).offset(x: -18, y: -12)
            Circle().fill(tint).frame(width: 54, height: 54).offset(x: 30, y: -3)
            HStack(spacing: 24) {
                ForEach(0..<2, id: \.self) { (_: Int) in
                    Circle().fill(Color(hex: 0x2D3648)).frame(width: 8, height: 8)
                }
            }
            .offset(y: 6)
            SmileArc().stroke(Color(hex: 0x2D3648), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .frame(width: 18, height: 5)
                .rotationEffect(.degrees(isTold ? 0 : 180))
                .offset(y: 21)
        }
    }
}

// MARK: Portefeuille

/// Trois cartes qui sortent du cuir. Un doigt : elles s'éventent.
struct OpenWallet: View {
    @State private var isFanned: Bool = false
    private let cards: [Color] = [Color(hex: 0xEF6A5B), Color(hex: 0xF6BE45), Color(hex: 0x4C9CF0)]

    var body: some View {
        Button { isFanned.toggle() } label: {
            ZStack {
                ForEach(0..<3, id: \.self) { (index: Int) in
                    let side: CGFloat = CGFloat(index) - 1
                    let spread: CGFloat = isFanned ? 22 : 7
                    let rise: CGFloat = isFanned ? -30 : -18 - 7 * abs(side)
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(cards[index])
                        .overlay(alignment: .topLeading) {
                            Capsule().fill(Color.white.opacity(0.55)).frame(width: 34, height: 6).padding(11)
                        }
                        .frame(width: 112, height: 76)
                        .rotationEffect(.degrees(Double(side) * (isFanned ? 17 : 6)), anchor: .bottom)
                        .offset(x: side * spread, y: rise)
                }
                pocket
            }
            .pltAnimation(.spring(duration: 0.45, bounce: 0.35), value: isFanned)
            .frame(width: 230, height: 170)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: isFanned)
        .accessibilityHidden(true)
    }

    private var pocket: some View {
        let leather: LinearGradient = LinearGradient(colors: [Color(hex: 0x9A6240), Color(hex: 0x6E4128)], startPoint: .top, endPoint: .bottom)
        return RoundedRectangle(cornerRadius: 18, style: .continuous).fill(leather)
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Color(hex: 0xE2B48C).opacity(0.7), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                    .padding(6)
            }
            .overlay(alignment: .trailing) {
                Capsule().fill(Color(hex: 0x5A331E)).frame(width: 40, height: 26)
                    .overlay { Circle().fill(Color(hex: 0xF1C368)).frame(width: 12, height: 12) }
                    .offset(x: 8)
            }
            .frame(width: 156, height: 88)
            .offset(y: 32)
    }
}

// MARK: Équipe

/// Les têtes de ceux qui bossent avec toi, toi au milieu. Personne de noté : des places à prendre.
struct CrewFaces: View {
    let names: [String]
    @State private var taps: Int = 0
    private let colors: [Color] = [Color(hex: 0xF0785A), Color(hex: 0x4C9CF0), Color(hex: 0xF0B93E), Color(hex: 0x9A7BEA)]
    private let ink: Color = Color(hex: 0x23262F)

    var body: some View {
        Button { taps += 1 } label: {
            HStack(spacing: -8) {
                seat(0)
                seat(1)
                face(color: Color(hex: 0x35C98A), size: 84, lean: 0).zIndex(1)
                seat(2)
                seat(3)
            }
            .frame(height: 110)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func seat(_ index: Int) -> some View {
        // Les places se remplissent en partant du milieu.
        let rank: Int = [2, 0, 1, 3][index]
        let size: CGFloat = index == 1 || index == 2 ? 66 : 52
        if rank < names.count {
            face(color: colors[rank], size: size, lean: index < 2 ? 9 : -9)
        } else if names.isEmpty {
            EmptySeat(size: size)
        }
    }

    private func face(color: Color, size: CGFloat, lean: Double) -> some View {
        return Circle().fill(color)
            .overlay { Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 2) }
            .overlay {
                VStack(spacing: size * 0.1) {
                    HStack(spacing: size * 0.22) {
                        Circle().fill(ink).frame(width: size * 0.1, height: size * 0.1)
                        Circle().fill(ink).frame(width: size * 0.1, height: size * 0.1)
                    }
                    SmileArc().stroke(ink, style: StrokeStyle(lineWidth: size * 0.05, lineCap: .round)).frame(width: size * 0.3, height: size * 0.09)
                }
            }
            .frame(width: size, height: size)
            .modifier(ObjectSway(trigger: taps, angle: lean == 0 ? 8 : lean, anchor: .bottom))
    }
}

private struct EmptySeat: View {
    @Environment(\.palette) private var palette
    let size: CGFloat

    var body: some View {
        Circle().fill(palette.heroOn.opacity(0.06))
            .overlay { Circle().strokeBorder(palette.heroOn.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [5, 5])) }
            .overlay { Image(systemName: "plus").font(.system(size: size * 0.28, weight: .bold)).foregroundStyle(palette.heroOn.opacity(0.5)) }
            .frame(width: size, height: size)
    }
}

// MARK: Échange

/// Deux créneaux qui changent de main à chaque toucher.
struct SwapSlots: View {
    @Environment(\.palette) private var palette
    @State private var isSwapped: Bool = false

    var body: some View {
        Button { isSwapped.toggle() } label: {
            ZStack {
                slot(Color(hex: 0x35C98A), symbol: "briefcase.fill")
                    .rotationEffect(.degrees(isSwapped ? 7 : -7))
                    .offset(x: isSwapped ? 46 : -46, y: isSwapped ? 12 : -8)
                slot(Color(hex: 0xF0785A), symbol: "bed.double.fill")
                    .rotationEffect(.degrees(isSwapped ? -7 : 7))
                    .offset(x: isSwapped ? -46 : 46, y: isSwapped ? -8 : 12)
                Circle().fill(palette.surfaceRaised)
                    .overlay { Circle().strokeBorder(palette.edge, lineWidth: 1) }
                    .overlay {
                        Image(systemName: "arrow.left.arrow.right").font(.system(size: 17, weight: .bold)).foregroundStyle(palette.textPrimary)
                            .rotationEffect(.degrees(isSwapped ? 180 : 0))
                    }
                    .frame(width: 44, height: 44)
            }
            .pltAnimation(.spring(duration: 0.55, bounce: 0.3), value: isSwapped)
            .frame(width: 230, height: 150)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .light), trigger: isSwapped)
        .accessibilityHidden(true)
    }

    private func slot(_ color: Color, symbol: String) -> some View {
        return RoundedRectangle(cornerRadius: 18, style: .continuous).fill(color)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 9) {
                    Image(systemName: symbol).font(.system(size: 19, weight: .bold)).foregroundStyle(Color.white)
                    Capsule().fill(Color.white.opacity(0.75)).frame(width: 46, height: 7)
                    Capsule().fill(Color.white.opacity(0.45)).frame(width: 30, height: 7)
                }
                .padding(14)
            }
            .frame(width: 98, height: 108)
    }
}

// MARK: Éphéméride

/// La page du jour, cochée : rien n'a bougé. Un doigt soulève la feuille.
struct TearOffDay: View {
    let date: Date
    var isChecked: Bool = false
    @State private var isLifted: Bool = false

    var body: some View {
        Button { isLifted.toggle() } label: {
            ZStack {
                sheet(number: next, isTop: false)
                sheet(number: date, isTop: true)
                    .rotation3DEffect(.degrees(isLifted ? 58 : 0), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.5)
                    .opacity(isLifted ? 0.92 : 1)
                binding
                if isChecked {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 34, weight: .bold))
                        .foregroundStyle(Color.white, Color(hex: 0x2FBE82))
                        .offset(x: 58, y: 58)
                }
            }
            .pltAnimation(.spring(duration: 0.5, bounce: 0.3), value: isLifted)
            .frame(width: 190, height: 164)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: isLifted)
        .accessibilityHidden(true)
    }

    private var next: Date { return Calendar.current.date(byAdding: .day, value: 1, to: date) ?? date }

    private func sheet(number: Date, isTop: Bool) -> some View {
        return RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(isTop ? Color(hex: 0xFFFDF7) : Color(hex: 0xE9E4D8))
            .overlay {
                VStack(spacing: 0) {
                    Text(DonneesText.capitalized(DonneesText.weekdays[Calendar.current.component(.weekday, from: number) - 1]))
                        .font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(Color(hex: 0xD9483C))
                    Text("\(Calendar.current.component(.day, from: number))")
                        .font(.system(size: 58, weight: .heavy, design: .rounded)).foregroundStyle(Color(hex: 0x24262E))
                }
                .padding(.top, 18)
            }
            .frame(width: 124, height: 130)
            .offset(y: 8)
    }

    private var binding: some View {
        UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 3, bottomTrailingRadius: 3, topTrailingRadius: 14, style: .continuous)
            .fill(Color(hex: 0xD9483C))
            .overlay {
                HStack(spacing: 44) {
                    ForEach(0..<2, id: \.self) { (_: Int) in
                        Circle().fill(Color(hex: 0x8E2A22)).frame(width: 9, height: 9)
                    }
                }
            }
            .frame(width: 124, height: 24)
            .offset(y: -57)
    }
}

// MARK: Chemise

/// Trois feuilles dans une chemise : rangées quand la copie tourne, à moitié dehors sinon.
struct PaperFolder: View {
    let isSafe: Bool
    @State private var taps: Int = 0
    private let papers: [Color] = [Color(hex: 0xFFFDF7), Color(hex: 0xDCE9FB), Color(hex: 0xFBE3DF)]

    var body: some View {
        Button { taps += 1 } label: {
            ZStack {
                UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 14, bottomTrailingRadius: 14, topTrailingRadius: 12, style: .continuous)
                    .fill(Color(hex: 0xD99A2B)).frame(width: 156, height: 108).offset(y: 18)
                UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 10, style: .continuous)
                    .fill(Color(hex: 0xD99A2B)).frame(width: 64, height: 22).offset(x: -46, y: -42)
                ForEach(0..<3, id: \.self) { (index: Int) in paper(index) }
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0xF9CE62), Color(hex: 0xEDB03A)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 164, height: 84).offset(y: 32)
                if isSafe {
                    Image(systemName: "checkmark").font(.system(size: 26, weight: .heavy)).foregroundStyle(Color(hex: 0x7A5108)).offset(y: 32)
                }
            }
            .modifier(ObjectSway(trigger: taps, angle: 4, anchor: .bottom))
            .pltAnimation(.spring(duration: 0.6, bounce: 0.25), value: isSafe)
            .frame(width: 210, height: 168)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pltTap)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityHidden(true)
    }

    private func paper(_ index: Int) -> some View {
        let side: CGFloat = CGFloat(index) - 1
        let height: CGFloat = isSafe ? 2 : -22 - 8 * abs(side - 1)
        return RoundedRectangle(cornerRadius: 7, style: .continuous).fill(papers[index])
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    Capsule().fill(Color(hex: 0x24262E).opacity(0.35)).frame(width: 44, height: 5)
                    Capsule().fill(Color(hex: 0x24262E).opacity(0.2)).frame(width: 58, height: 5)
                    Capsule().fill(Color(hex: 0x24262E).opacity(0.2)).frame(width: 36, height: 5)
                }
                .padding(11)
            }
            .frame(width: 92, height: 92)
            .rotationEffect(.degrees(isSafe ? 0 : Double(side) * 11), anchor: .bottom)
            .offset(x: side * (isSafe ? 6 : 24), y: height)
    }
}
