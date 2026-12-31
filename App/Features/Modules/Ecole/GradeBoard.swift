import SwiftUI

/// Le tableau noir : la moyenne à la craie, et son tracé note après note. Un coup d'éponge efface tout et ça se réécrit.
struct GradeBoard: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.pltReduceAnimations) private var reducesAnimations
    /// Vide : le tableau attend sa première note.
    let average: Double?
    let path: [Double]
    let note: String
    @State private var wipes: Int = 0

    private static let slate: Color = Color(hex: 0x21433A)
    private static let wood: Color = Color(hex: 0xB9854F)
    private static let chalk: Color = Color(hex: 0xF4F3EA)
    private static let yellow: Color = Color(hex: 0xF7DE7C)

    private var isStill: Bool { return reducesMotion || reducesAnimations }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                GradeBoard.slate
                smears
                PLTGrow { (growth: Double) in written(growth) }
                    // Une note de plus : la craie repasse.
                    .id(path.count + wipes * 1_000)
                    .transition(.opacity)
            }
            .frame(height: 178)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay { if !isStill { Sponge(count: wipes) } }
            .padding(7)
            .background(GradeBoard.wood, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            ledge
        }
        .contentShape(Rectangle())
        .onTapGesture { wipe() }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: wipes)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(average.map { "\(Grades.text($0)) de moyenne" } ?? "Pas encore de note")
    }

    private func wipe() {
        if isStill || average == nil { return }
        withAnimation(.easeInOut(duration: 0.25).delay(0.35)) { wipes += 1 }
    }

    private func written(_ growth: Double) -> some View {
        ZStack(alignment: .topLeading) {
            if path.count > 1 {
                ChalkGrid(range: range).stroke(GradeBoard.chalk.opacity(0.16), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))
                ChalkPath(values: path, range: range)
                    .trim(from: 0, to: CGFloat(growth))
                    .stroke(GradeBoard.yellow.opacity(0.35), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                ChalkPath(values: path, range: range)
                    .trim(from: 0, to: CGFloat(growth))
                    .stroke(GradeBoard.yellow, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round, dash: [9, 1.2, 14, 0.8]))
                ChalkDots(values: path, range: range).fill(GradeBoard.chalk).opacity(growth)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(average.map { Grades.text($0) } ?? "?")
                        .font(.custom("Chalkduster", fixedSize: 46))
                    Text("/20").font(.custom("Chalkduster", fixedSize: 18)).opacity(0.7)
                }
                Text(note).font(.custom("Chalkduster", fixedSize: 14)).opacity(0.85).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(GradeBoard.chalk)
            .padding(.horizontal, 18)
            .padding(.top, 10)
            // Écrit de gauche à droite.
            .mask(alignment: .leading) {
                GeometryReader { (box: GeometryProxy) in Rectangle().frame(width: box.size.width * CGFloat(min(1, growth * 1.4))) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Du bas vers le haut du tracé, avec un point de marge.
    private var range: ClosedRange<Double> {
        let low: Double = (path.min() ?? 8).rounded(.down) - 1
        let high: Double = (path.max() ?? 12).rounded(.up) + 1
        return max(0, low)...min(20, max(high, low + 3))
    }

    /// Les traces du dernier coup d'éponge.
    private var smears: some View {
        ZStack {
            Ellipse().fill(GradeBoard.chalk.opacity(0.05)).frame(width: 220, height: 60).rotationEffect(.degrees(-9)).offset(x: 50, y: -30)
            Ellipse().fill(GradeBoard.chalk.opacity(0.04)).frame(width: 260, height: 46).rotationEffect(.degrees(6)).offset(x: -40, y: 46)
        }
    }

    private var ledge: some View {
        HStack(spacing: 10) {
            Capsule().fill(GradeBoard.chalk).frame(width: 34, height: 6)
            Capsule().fill(GradeBoard.yellow).frame(width: 22, height: 6)
            Spacer(minLength: 0)
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color(hex: 0xE9A23B)).frame(width: 40, height: 11)
        }
        .padding(.horizontal, 26)
        .frame(height: 14, alignment: .bottom)
        .background(alignment: .bottom) { Capsule().fill(Color(hex: 0x8D6237)).frame(height: 5).padding(.horizontal, 8).offset(y: 4) }
    }
}

private enum Chalk {
    /// Le tracé tient en bas du tableau, sous les mots.
    static func point(_ index: Int, of values: [Double], range: ClosedRange<Double>, in rect: CGRect) -> CGPoint {
        let part: CGFloat = values.count < 2 ? 0.5 : CGFloat(index) / CGFloat(values.count - 1)
        let height: Double = (values[index] - range.lowerBound) / max(0.1, range.upperBound - range.lowerBound)
        return CGPoint(x: rect.minX + 24 + (rect.width - 48) * part, y: rect.maxY - 14 - (rect.height - 112) * CGFloat(height))
    }
}

private struct ChalkPath: Shape {
    let values: [Double]
    let range: ClosedRange<Double>

    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        path.addLines(values.indices.map { Chalk.point($0, of: values, range: range, in: rect) })
        return path
    }
}

private struct ChalkDots: Shape {
    let values: [Double]
    let range: ClosedRange<Double>

    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        for index in values.indices {
            let center: CGPoint = Chalk.point(index, of: values, range: range, in: rect)
            let radius: CGFloat = index == values.count - 1 ? 5.5 : 3
            path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        }
        return path
    }
}

/// Un trait par point entier.
private struct ChalkGrid: Shape {
    let range: ClosedRange<Double>

    func path(in rect: CGRect) -> Path {
        var path: Path = Path()
        for value in Int(range.lowerBound)...Int(range.upperBound) {
            let y: CGFloat = Chalk.point(0, of: [Double(value)], range: range, in: rect).y
            path.addLines([CGPoint(x: rect.minX + 16, y: y), CGPoint(x: rect.maxX - 16, y: y)])
        }
        return path
    }
}

/// L'éponge traverse le tableau et l'essuie.
private struct Sponge: View {
    let count: Int

    private struct Move {
        var x: CGFloat = -0.2
        var y: CGFloat = 0
        var opacity: Double = 0
    }

    var body: some View {
        GeometryReader { (box: GeometryProxy) in
            Color.clear.keyframeAnimator(initialValue: Move(), trigger: count) { (view, move: Move) in
                view.overlay(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(hex: 0xE9A23B))
                        .frame(width: 74, height: 40)
                        .rotationEffect(.degrees(-14))
                        .offset(x: box.size.width * move.x, y: box.size.height * 0.4 + move.y)
                        .opacity(move.opacity)
                }
            } keyframes: { (_: Move) in
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(1, duration: 0.05)
                    LinearKeyframe(1, duration: 0.6)
                    LinearKeyframe(0, duration: 0.1)
                }
                KeyframeTrack(\.x) {
                    LinearKeyframe(-0.2, duration: 0.05)
                    CubicKeyframe(1.05, duration: 0.65)
                }
                KeyframeTrack(\.y) {
                    CubicKeyframe(-46, duration: 0.18)
                    CubicKeyframe(40, duration: 0.18)
                    CubicKeyframe(-30, duration: 0.18)
                    CubicKeyframe(10, duration: 0.16)
                }
            }
        }
        .allowsHitTesting(false)
        .clipped()
    }
}
